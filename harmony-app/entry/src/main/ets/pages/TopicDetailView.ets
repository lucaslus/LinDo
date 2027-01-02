// @contract
// Owned state:    TopicTimingsQueue & topic reader UI state
// Inputs/Events:  TopicDetail, post reactions/replies/timings
// Forbidden:      poisoning clearance tickets on timings challenges
// Log tag:        [harmony.topic_detail]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { TitleGlass } from '../core/theme/ImmersiveGlass';
import { BasicListDataSource, KeyedListEntry } from '../core/model/BasicListDataSource';
import { GlassTitleBar } from '../ui/GlassTitleBar';
import { RefreshActionIcon } from '../ui/RefreshActionIcon';
import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { inputMethod } from '@kit.IMEKit';
import { PostFloorCard } from '../components/PostFloorCard';
import { TopicTitleText } from '../components/TopicTitleText';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  CategoryMeta,
  GrantedBadgeItem,
  PollModel,
  PostItem,
  PostReactionChip,
  TopicDetail,
  TopicSummary
} from '../core/model/LinuxDoModels';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient, TimingsSendResult } from '../core/network/DiscourseClient';
import { NetworkPolicyEngine } from '../core/network/NetworkPolicyEngine';
import {
  extractAllGalleryImages,
  parseDiscourseCooked,
  RichImageItem
} from '../core/render/DiscourseRichParser';
import { postPreviewText } from '../core/render/PostPreviewText';
import { LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';
import {
  ForumSpecialEmbedSpec,
  LinuxDoInternalRoute,
  LinuxDoSiteRules
} from '../core/site/LinuxDoSiteRules';
import { TopicLastViewedFloorStore } from '../core/site/TopicLastViewedFloorStore';
import { APP_STORAGE_APP_IN_FOREGROUND } from '../entryability/EntryAbility';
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
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  APP_STORAGE_READER_SCROLLING,
  BackNavigationBridge,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_READER_CACHED_COUNT,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO,
  ReaderDwellReadTracker,
  readerControlsBottomVp,
  readerViewportBottomVp
} from '../ui/layout/LayoutMetrics';
import { OpenTopicBar, OpenTopicTabEntry } from '../ui/CommunityCustomization';
import { LinDoIcon } from '../components/LinDoIcon';
import { BadgeDetailBottomSheet, SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { EarlierRepliesControl, EarlierRepliesLoadingPill } from '../ui/EarlierRepliesControl';
import { LinDoLoadFailure, LinDoLoadingIndicator, LinDoMascot, LinDoWaveDots } from '../ui/LinDoMascot';
import { AppIconArtworkKey } from '../ui/LinDoAppIcon';
import { ReaderEmptyState } from '../ui/ReaderEmptyState';
import { BookmarkEditorDialog, BookmarkEditorTarget } from '../ui/BookmarkEditorDialog';
import {
  extractMultiPostTocHeadings,
  FlagPostDialog,
  PostRevisionsDialog,
  ReactionUsersDialog,
  TocHeadingEntry,
  TopicTocDialog
} from '../ui/ReaderEnhancementsSheet';
import { TopicFloorCounterCapsule } from '../ui/TopicFloorNavigator';
import { EdgeVerticalFloorScrubber, TopicVerticalGlassFloorRail } from '../ui/VerticalFloorScrubber';
import { TopicNotificationLevelDialog } from '../ui/Wave2RichMediaViews';
import { TopicExportSheet } from '../ui/TopicExportSheet';
import {
  applyImmersivePaperPalette,
  computeImmersiveHorizontalInsetVp,
  JumpToFirstCommentPill,
  LindoImmersiveFloatingTopBar,
  LindoImmersiveTypographySheet,
  LindoReaderMiniTimelinePill,
  LindoTopicMapCard,
  resolveImmersiveFontDeltaFp,
  resolveImmersiveFontFamilyName
} from '../ui/ReaderModeComponents';

import {
  clearPendingTopicTimings,
  pauseAndDropPendingTopicTimingsForColdVerify,
  TopicTimingsQueue
} from './topic/TopicTimingsQueue';
export {
  clearPendingTopicTimings,
  pauseAndDropPendingTopicTimingsForColdVerify,
  TopicTimingsQueue
} from './topic/TopicTimingsQueue';

@Component
struct SecondaryToolChip {
  @Prop iconName: string = '';
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};

  build() {
    Row({ space: 4 }) {
      LinDoIcon({ name: this.iconName, sizeVp: 14, color: this.active ? this.palette.brandGold : this.palette.inkSecondary })
      Text(this.label)
        .fontSize(12.5)
        .fontWeight(this.active ? 600 : FontWeight.Normal)
        .fontColor(this.active ? this.palette.inkPrimary : this.palette.inkSecondary)
    }
    .height(30)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
struct ReaderHeaderTagChip {
  @Prop rawTag: string = '';
  @Prop fontScale: number = 1.0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onSelectTag: (tag: string) => void = () => {};

  private tagLabel(): string {
    return this.rawTag.startsWith('#') ? this.rawTag.substring(1) : this.rawTag;
  }

  private tagVisual(): TagVisualSpec {
    return resolveOfficialTagVisual(this.rawTag);
  }

  build() {
    Row({ space: 4 }) {
      LinDoIcon({
        name: this.tagVisual().isFallback ? 'FaTag' : this.tagVisual().iconName,
        sizeVp: this.tagVisual().isFallback ? 10.5 : 11.5,
        color: this.tagVisual().isFallback ? this.palette.inkSecondary : this.tagVisual().colorHex
      })
      Text(this.tagLabel())
        .fontSize(12.2 * this.fontScale)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.tagVisual().isFallback ? this.palette.inkSecondary : this.tagVisual().colorHex)
    }
    .padding({ right: 10, top: 3, bottom: 3 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onSelectTag(this.rawTag);
    })
  }
}

/**
 * 1:1 复刻 Android `CommunityTopicReaderPane`：
 * - 顶栏：返回/宽屏收起左侧栏、左对齐随滚动动态切换标题（可展开 21vp->20vp）、原地刷新（带悬浮反馈胶囊）、收藏确认、更多二级工具条（含私信归档）；
 * - 帖子头：Emoji 短码标题 + 分类/标签 + 已解答直达跳转 + 浏览/回复数 + AI 总结 / 增强本地摘要 + 无缝筛选切换（缓存全部视图与主楼）；
 * - 流式分页：顶部安静型 `EarlierRepliesControl` + 中间未加载楼层缝隙展开 (`middleGapStreamIdsBetween`) + 尾部自动加载 + 末尾增量尾刷新 (`TopicTailRefresh`) + 精确跳楼与 1.6s 高亮自动消退；
 * - 实时新回复顶部胶囊、删除回复二次确认、反应数组完整同步、`BackNavigationBridge` 返回栈、零回复响应态与 OP 头像推荐话题。
 */
class ReaderPostRowEntry implements KeyedListEntry {
  readonly renderKey: string;
  readonly post: PostItem;

  constructor(renderKey: string, post: PostItem) {
    this.renderKey = renderKey;
    this.post = post;
  }
}

@Component
export struct TopicDetailView {
  @Prop @Watch('syncPostDataSource') palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop @Watch('syncPostDataSource') fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop @Watch('syncPostDataSource') bottomAvoidVp: number = 0;
  @Prop dockClearanceVp: number = 0;
  @Prop stackedDockVp: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop isWideSplit: boolean = false;
  @Prop feedCollapsed: boolean = false;
  @Prop keepOpenTopics: boolean = false;
  @Prop openTopics: OpenTopicTabEntry[] = [];
  @Prop @Watch('syncPostDataSource') enableAnimations: boolean = true;
  @Prop appIconArtwork: AppIconArtworkKey = 'emblem_auto';
  @Prop hideMascot: boolean = false;
  @Prop @Watch('syncPostDataSource') showExactPostTime: boolean = false;
  @Prop @Watch('syncPostDataSource') compactAdjacentReplyQuote: boolean = true;
  @Prop quickImmersiveReader: boolean = true;
  @Prop defaultImmersiveReader: boolean = false;
  @Prop verticalFloorScrubber: boolean = true;
  @Prop echRoutingMode: string = 'smart_auto';
  @Prop @Watch('onAuthOwnerChanged') isLoggedIn: boolean = false;
  @Prop @Watch('syncPostDataSource') isStaffUser: boolean = false;
  @Prop @Watch('syncPostDataSource') currentUserId: number = 0;
  @Prop @Watch('onAuthOwnerChanged') currentUsername: string = '';
  @Prop @Watch('onAppForegroundChanged') paneActive: boolean = true;
  @Prop @Watch('onDetailPropChanged') detail: TopicDetail | null = null;
  @Prop loading: boolean = false;
  @Prop errorMessage: string = '';
  @Prop challengeRequired: boolean = false;
  @Prop @Watch('onHighlightedFloorChanged') highlightedPostNumber: number = 0;
  @Prop scrollToPostNumber: number = 0;
  @Prop @Watch('onScrollRequestChanged') scrollToPostSeq: number = 0;
  @Prop scrollToPostAlignTail: boolean = false;
  @Prop scrollToPostFocusFooter: boolean = false;
  @Prop rememberReadingFloor: boolean = true;
  @Prop @Watch('onResumedBannerPropsChanged') resumedFromHistory: boolean = false;
  @Prop @Watch('onResumedBannerPropsChanged') resumedFloor: number = 0;
  @Prop @Watch('onResumedBannerPropsChanged') resumedBannerSeq: number = 0;
  @Prop initialScrollIndex: number = 0;
  @Prop initialScrollOffset: number = 0;
  @Prop initialFilterMode: string = '';
  @Prop @Watch('syncPostDataSource') flatPostStreamLayout: boolean = false;
  @Prop @Watch('syncPostDataSource') expandFloorRepliesByDefault: boolean = false;
  @Prop quickSilentBookmark: boolean = false;
  @Prop @Watch('syncPostDataSource') showPostSignatures: boolean = true;
  @Prop @Watch('syncPostDataSource') playAnimatedSignatures: boolean = true;
  @Prop isTopicPinned: boolean = false;
  @Prop paneWidthVp: number = 0;
  @Prop @Watch('syncPostDataSource') readerFontFamily: string = 'sans';
  @Prop @Watch('syncPostDataSource') readerFontStep: number = 0;
  @Prop @Watch('syncPostDataSource') readerWidthMode: string = 'standard';
  @Prop @Watch('syncPostDataSource') readerPaperMode: string = 'theme';

  onChangeReaderFontFamily: (family: string) => void = () => {};
  onChangeReaderFontStep: (step: number) => void = () => {};
  onChangeReaderWidthMode: (mode: string) => void = () => {};
  onChangeReaderPaperMode: (mode: string) => void = () => {};

  onReadingFloorChanged: (topicId: number, floor: number) => void = () => {};
  onOpenTopicStateChanged: (topicId: number, scrollIndex: number, scrollOffset: number, filterMode: string) => void = () => {};
  onBack: () => void = () => {};
  onToggleFeedPaneCollapse: () => void = () => {};
  onSetFeedCollapsedForImmersive: (collapsed: boolean) => void = () => {};
  onSwitchNetworkModeAndRetry: (mode: string) => void = () => {};
  onSelectOpenTopic: (entry: OpenTopicTabEntry) => void = () => {};
  onCloseTopic: (topicId: number) => void = () => {};
  onCloseAllTopics: () => void = () => {};
  onActionsWidthChange: (widthVp: number) => void = () => {};
  onModalOverlayChanged: (active: boolean) => void = () => {};
  onReload: () => void = () => {};
  onDetailUpdated: (updated: TopicDetail, isFiltered?: boolean) => void = () => {};
  onTriggerVerify: () => void = () => {};
  onOpenInWeb: (url: string, title: string, compactSheet?: boolean) => void = () => {};
  onOpenInternalRoute: (route: LinuxDoInternalRoute) => void = () => {};
  onOpenComposerReply: (topicId: number, postNumber: number, targetAuthor: string, quotedText: string) => void = () => {};
  onOpenComposerEdit: (post: PostItem) => void = () => {};
  onRequireLogin: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenImages: (images: RichImageItem[], index: number) => void = () => {};
  onSelectTag: (tag: string) => void = () => {};
  onSelectCategoryName: (catName: string) => void = () => {};
  onTogglePinTopic: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  private listScroller: Scroller = new Scroller();
  private firstVisibleIdx: number = 0;
  @State private displayReadingFloor: number = 1;
  @State private scrolledPastHeader: boolean = false;
  @State private expandTopBarTitle: boolean = false;
  @State private readerTitlePillHeightVp: number = 42;
  @State private showSecondaryStrip: boolean = false;
  @State @Watch('syncPostDataSource') private showSearchStrip: boolean = false;
  @State @Watch('syncPostDataSource') private searchKeyword: string = '';
  @State private searchMatchCursor: number = 0;
  @State @Watch('syncPostDataSource') private localHighlightFloor: number = 0;
  @State @Watch('notifyModalOverlayState') private showPmMembers: boolean = false;
  @State private pmMemberBusy: boolean = false;
  @State private pmInviteName: string = '';
  @State private pmConfirmRemove: string = '';
  @State private pmMemberError: string = '';
  private pmMemberEpoch: number = 0;
  @State @Watch('notifyModalOverlayState') private showNotifDialog: boolean = false;
  @State @Watch('notifyModalOverlayState') private showFloorNavigator: boolean = false;
  @State private returnFloorNumber: number = 0;
  @State private showResumedBanner: boolean = false;
  @State private resumedBannerFloor: number = 0;
  @State private loadingOpForEdit: boolean = false;
  @State private measuredTopBarHeightVp: number = 0;
  @State private measuredReaderActionsHeightVp: number = 0;

  @State @Watch('syncPostDataSource') private filterMode: 'all' | 'summary' | 'only_op' | 'only_me' = 'all';
  @State private footerTopicTab: 'related' | 'recommended' = 'related';
  private lastSuggestedAvatarTapAtMs: number = 0;
  @State @Watch('syncPostDataSource') private filterSwitching: boolean = false;
  @State private inPlaceRefreshing: boolean = false;
  @State private lastRefreshFailed: boolean = false;
  @State private pullRefreshing: boolean = false;
  @State private pullRefreshStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pullDragPastThreshold: boolean = false;
  @State private refreshNotice: string = '';
  @State private loadingEarlier: boolean = false;
  @State private earlierError: string = '';
  @State private earlierNeedsVerify: boolean = false;
  @State private loadingLater: boolean = false;
  @State private laterError: string = '';
  @State private laterNeedsVerify: boolean = false;
  @State @Watch('syncPostDataSource') private loadingGapKeys: string[] = [];
  @State @Watch('syncPostDataSource') private failedGapKeys: string[] = [];
  @State private fetchingJumpWindow: boolean = false;
  @State private tailRefreshing: boolean = false;
  @State private tailRefreshFeedback: string = '';

  @State private aiSummaryVisible: boolean = false;
  @State private aiSummaryLoading: boolean = false;
  @State private aiSummaryText: string = '';
  @State private aiSummaryRemote: boolean = false;
  @State private copiedLink: boolean = false;
  @State @Watch('notifyModalOverlayState') private confirmUnbookmarkTopic: boolean = false;
  @State @Watch('notifyModalOverlayState') private pendingDeletePost: PostItem | null = null;
  @State private deletePostBusy: boolean = false;
  @State private pmArchiveBusy: boolean = false;
  @State private pmArchivedLocal: boolean = false;
  @State @Watch('notifyModalOverlayState') private showTocDialog: boolean = false;
  @State @Watch('notifyModalOverlayState') private revisionsPost: PostItem | null = null;
  @State @Watch('notifyModalOverlayState') private reactionUsersPost: PostItem | null = null;
  @State @Watch('notifyModalOverlayState') private bookmarkEditorTarget: BookmarkEditorTarget | null = null;
  @State @Watch('notifyModalOverlayState') private flagPost: PostItem | null = null;
  @State @Watch('notifyModalOverlayState') private inspectedBadge: GrantedBadgeItem | null = null;
  @State @Watch('syncPostDataSource') private immersiveReaderActive: boolean = false;
  @State private immersiveChromeVisible: boolean = true;
  @StorageProp(FOCUS_SCROLL_AUTO_HIDE_KEY) @Watch('onFocusAutoHideChanged') private focusScrollAutoHide: boolean = false;
  @State @Watch('syncPostDataSource') private inlineExpandedPostIds: number[] = [];
  private userInlineExpandedIds: Set<number> = new Set<number>();
  private prevPostNumberByNumber: Map<number, number> = new Map<number, number>();
  @State @Watch('notifyModalOverlayState') private showImmersiveTypographySheet: boolean = false;
  @State @Watch('notifyModalOverlayState') private showTopicExportSheet: boolean = false;
  private wasFeedCollapsedBeforeImmersive: boolean = false;
  private immersiveScrollAccumVp: number = 0;

  private onFocusAutoHideChanged(): void {
    this.immersiveScrollAccumVp = 0;
    if (!this.focusScrollAutoHide && !this.immersiveReaderActive) {
      this.immersiveChromeVisible = true;
    }
  }
  private listScrolling: boolean = false;
  @State private measuredPaneWidthVp: number = 0;
  @State private measuredPaneHeightVp: number = 0;
  @State private scrubPreviewFloor: number = 0;
  private scrubStartFloor: number = 1;
  private dwellReadFloors: number[] = [];
  private static readonly EMPTY_CHILD_REPLIES: PostItem[] = [];
  private memoReaderBasePalette: LinDoPalette | null = null;
  private memoReaderActive: boolean = false;
  private memoReaderPaperMode: string = '';
  private memoReaderPalette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  private readonly postDataSource: BasicListDataSource<ReaderPostRowEntry> = new BasicListDataSource<ReaderPostRowEntry>();
  private resolveDetailStreamIds: () => number[] = (): number[] => (this.detail !== null ? this.detail.streamIds : []);
  @State private pendingNewReplyCount: number = 0;
  @State private pendingNewReplyFirstFloor: number = 0;
  private visibleBottomFloor: number = 1;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) @Watch('onKeyboardHeightChanged') private keyboardHeightVp: number = 0;
  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) @Watch('onAppForegroundChanged') private appInForeground: boolean = true;

  private disposed: boolean = false;
  private pendingTimers: Set<number> = new Set<number>();
  private cachedAllDetail: TopicDetail | null = null;
  private expectingFilterPropEcho: boolean = false;
  private timingTopicId: number = 0;
  private timingGeneration: number = -1;
  private lastReadingTickMs: number = 0;
  private timingFloorTotals: Map<number, number> = new Map<number, number>();
  private timingFloorDwell: Map<number, number> = new Map<number, number>();
  private timingTickTimer: number = -1;
  private timingAccumulatedSinceFlushMs: number = 0;
  private timingUnreadRushPending: boolean = false;
  private lastScrolledAtMs: number = Date.now();
  private livePollTimer: number = -1;
  private livePollInFlight: boolean = false;
  private livePollActiveUntilMs: number = 0;
  private livePollIdleEmptyPolls: number = 0;
  private livePollFailures: number = 0;
  private livePollRetryAtMs: number = 0;
  private livePollStoppedForAuth: boolean = false;
  private visibleFloors: number[] = [];
  private lastResetTopicId: number = 0;
  private refreshReqSeq: number = 0;
  private filterReqSeq: number = 0;
  private jumpReqSeq: number = 0;
  private refreshNoticeSeq: number = 0;
  private tailFeedbackSeq: number = 0;
  private highlightClearSeq: number = 0;
  private scrollSettleSeq: number = 0;
  private pullRefreshSafetySeq: number = 0;
  private backInterceptorId: number = 0;
  private lastAutoScrolledHighlightKey: string = '';
  private lastHandledScrollSeq: number = 0;
  private suppressAutoLoadEarlierUntilMs: number = 0;
  private resumedBannerTimerId: number = -1;
  private floorPersistTimerId: number = -1;
  private floorPersistReady: boolean = false;
  private userScrolledTopic: boolean = false;
  private alreadyReadPosts: Set<number> = new Set<number>();
  private lastTimingFlushAtMs: number = 0;
  private static readonly MIN_RUSH_FLUSH_GAP_MS: number = 6000;
  private static readonly TIMING_FLUSH_INTERVAL_MS: number = 60000;
  private static readonly TIMING_PAUSE_UNLESS_SCROLLED_MS: number = 180000;
  private static readonly TIMING_UNREAD_RUSH_DWELL_MS: number = 1000;
  private static readonly TIMING_MAX_PER_POST_MS: number = 360000;
  private static readonly LIVE_POLL_QUIET_MS: number = 60000;
  private static readonly LIVE_POLL_ACTIVE_MS: number = 30000;
  private static readonly LIVE_POLL_ACTIVE_WINDOW_MS: number = 120000;
  private static readonly LIVE_POLL_MAX_BACKOFF_MS: number = 300000;

  private scheduleSafeTimeout(fn: () => void, delayMs: number): number {
    if (this.disposed) {
      return -1;
    }
    const id: number = setTimeout(() => {
      this.pendingTimers.delete(id);
      if (!this.disposed) {
        fn();
      }
    }, delayMs);
    this.pendingTimers.add(id);
    return id;
  }

  private clearAllPendingTimers(): void {
    this.pendingTimers.forEach((id: number) => {
      clearTimeout(id);
    });
    this.pendingTimers.clear();
  }

  private onAuthOwnerChanged(): void {
    this.closePmMembers();
    const resetOccurred: boolean = TopicTimingsQueue.syncOwner(this.isLoggedIn, this.currentUsername);
    if (resetOccurred || !this.isLoggedIn || this.timingGeneration !== ArkWebApiBridge.shared().getSessionGen()) {
      this.resetReadingClock(0, Date.now());
    }
    if (this.isLoggedIn && this.currentUsername.length > 0 && this.detail !== null && this.timingTopicId === 0) {
      this.resetReadingClock(this.detail.id, Date.now());
    }
    this.syncPostDataSource();
  }

  private setReaderScrolling(scrolling: boolean): void {
    if (this.listScrolling === scrolling) {
      return;
    }
    this.listScrolling = scrolling;
    AppStorage.setOrCreate(APP_STORAGE_READER_SCROLLING, scrolling);
  }

  private updatePullOffset(offset: number): void {
    const past: boolean = offset >= 24;
    if (past !== this.pullDragPastThreshold) {
      this.pullDragPastThreshold = past;
    }
  }

  private buildPostFingerprint(post: PostItem): string {
    let rSum: string = post.reactions.length.toString();
    for (let i = 0; i < post.reactions.length; i++) {
      const r: PostReactionChip = post.reactions[i];
      rSum += '_' + r.id + ':' + r.count.toString();
    }
    let pSum: string = post.polls.length.toString();
    for (let i = 0; i < post.polls.length; i++) {
      pSum += '_' + post.polls[i].name + ':' + post.polls[i].voters.toString() + ':' + post.polls[i].options.length.toString();
    }
    return post.id.toString() + '_' +
      post.version.toString() + '_' +
      post.cookedHtml.length.toString() + '_' +
      post.likeCount.toString() + '_' +
      (post.likedByMe ? '1' : '0') + '_' +
      post.myReactionId + '_' +
      (post.bookmarked ? 'b1' : 'b0') + '_' +
      post.bookmarkId.toString() + '_' +
      post.bookmarkName + '_' +
      post.bookmarkReminderAtIso + '_' +
      (post.isAcceptedAnswer ? 'a1' : 'a0') + '_' +
      (post.canAcceptAnswer ? 'ca1' : 'ca0') + '_' +
      (post.canEdit ? 'e1' : 'e0') + '_' +
      (post.canDelete ? 'd1' : 'd0') + '_' +
      (post.yours ? 'y1' : 'y0') + '_' +
      post.deletedAtIso + '_' +
      post.replyCount.toString() + '_' +
      post.boosts.length.toString() + '_' +
      post.authorBadges.length.toString() + '_' +
      post.userSignature.length.toString() + '_' +
      rSum + '_' +
      pSum;
  }

  private postRenderKey(post: PostItem, activePalette: LinDoPalette, previousPostNumber: number): string {
    const live: PostItem = this.resolveLivePostById(post.id, post);
    const replied: PostItem | null = this.findLoadedPostByNumber(live.replyToPostNumber);
    const childLen: number = this.findLocalChildReplies(post.postNumber).length;
    const gapIdsLen: number = this.middleGapIdsAfterPost(post.id).length;
    const gapKey: string = this.middleGapKeyForPost(post.id);
    const gapLoading: boolean = this.loadingGapKeys.includes(gapKey);
    const gapFailed: boolean = this.failedGapKeys.includes(gapKey);
    const highlighted: boolean = (this.highlightedPostNumber > 0 && post.postNumber === this.highlightedPostNumber) ||
      (this.localHighlightFloor > 0 && post.postNumber === this.localHighlightFloor);
    const activeKw: string = this.showSearchStrip ? this.searchKeyword : '';
    const lastRead: number = this.detail !== null ? this.detail.lastReadPostNumber : 0;
    const opSuffix: string = post.postNumber === 1
      ? ('_op_' + this.totalFloorCount().toString() + '_' + (this.detail !== null && this.detail.hasSummary ? '1' : '0') + '_' + (this.detail !== null ? this.detail.streamIds.length : 0).toString())
      : '';
    return this.buildPostFingerprint(live) + '_' +
      (replied !== null ? replied.id.toString() + '_' + replied.version.toString() : '0') + '_' +
      childLen.toString() + '_' +
      gapIdsLen.toString() + (gapLoading ? 'l' : (gapFailed ? 'f' : 'n')) + '_' +
      lastRead.toString() + '_' +
      (highlighted ? 'h1' : 'h0') + '_' +
      activeKw + '_' +
      this.filterMode + '_' +
      (this.filterSwitching ? 'fs1' : 'fs0') + '_' +
      (this.isLoggedIn ? 'li1' : 'li0') + '_' +
      (this.isStaffUser ? 'st1' : 'st0') + '_' +
      this.currentUserId.toString() + '_' +
      this.currentUsername + '_' +
      (this.enableAnimations ? 'ea1' : 'ea0') + '_' +
      (this.flatPostStreamLayout ? 'fl1' : 'fl0') + '_' +
      (this.expandFloorRepliesByDefault ? 'ex1' : 'ex0') + '_' +
      (this.showPostSignatures ? 'sg1' : 'sg0') + '_' +
      (this.playAnimatedSignatures ? 'sa1' : 'sa0') + '_' +
      (this.showExactPostTime ? 'et1' : 'et0') + '_' +
      (this.compactAdjacentReplyQuote ? 'cq1' : 'cq0') + '_' +
      (this.inlineExpandedPostIds.includes(post.id) ? 'ae1' : 'ae0') + '_' +
      this.paneWidthBucketKey() + '_' +
      previousPostNumber.toString() + '_' +
      (this.immersiveReaderActive ? 'im1' : 'im0') + '_' +
      this.readerFontFamily + '_' +
      this.readerFontStep.toString() + '_' +
      this.readerWidthMode + '_' +
      this.readerPaperMode + '_' +
      activePalette.cardSurface + '_' +
      Math.round(this.fontScale * 100).toString() + '_' +
      Math.round(this.bottomAvoidVp).toString() +
      opSuffix;
  }

  private effectivePaneWidthVp(): number {
    if (this.measuredPaneWidthVp > 0) {
      return this.measuredPaneWidthVp;
    }
    return this.paneWidthVp > 0 ? this.paneWidthVp : 390;
  }

  private paneWidthBucketKey(): string {
    const w: number = this.effectivePaneWidthVp();
    if (w < 360) {
      return 'xs';
    }
    if (w < 460) {
      return 'sm';
    }
    if (w < 560) {
      return 'md';
    }
    return 'lg';
  }

  private previousLoadedPostNumber(postNumber: number): number {
    const mapped: number | undefined = this.prevPostNumberByNumber.get(postNumber);
    return mapped !== undefined ? mapped : 0;
  }

  private recordUserInlineExpanded(postId: number, expanded: boolean): void {
    if (expanded) {
      this.userInlineExpandedIds.add(postId);
    } else {
      this.userInlineExpandedIds.delete(postId);
    }
  }

  private isInlineExpandedForPost(postId: number): boolean {
    return this.userInlineExpandedIds.has(postId) || this.inlineExpandedPostIds.includes(postId);
  }

  private setAutoExpandedForPost(postId: number, expanded: boolean): void {
    this.recordUserInlineExpanded(postId, expanded);
    const exists: boolean = this.inlineExpandedPostIds.includes(postId);
    if (expanded && !exists) {
      this.inlineExpandedPostIds = this.inlineExpandedPostIds.concat([postId]);
    } else if (!expanded && exists) {
      this.inlineExpandedPostIds = this.inlineExpandedPostIds.filter((id: number) => id !== postId);
    }
  }

  private autoExpandInlineParentForFloor(targetFloor: number): void {
    if (this.flatPostStreamLayout || this.detail === null || targetFloor <= 1) {
      return;
    }
    const targetPost: PostItem | null = this.findLoadedPostByNumber(targetFloor);
    if (targetPost === null || targetPost.replyToPostNumber <= 0) {
      return;
    }
    const parentPost: PostItem | null = this.findLoadedPostByNumber(targetPost.replyToPostNumber);
    if (parentPost !== null && parentPost.id > 0) {
      this.setAutoExpandedForPost(parentPost.id, true);
    }
  }

  private setImmersiveReaderActive(nextActive: boolean): void {
    if (this.immersiveReaderActive === nextActive) {
      if (nextActive) {
        this.immersiveChromeVisible = true;
      }
      return;
    }
    this.immersiveReaderActive = nextActive;
    this.immersiveChromeVisible = true;
    this.immersiveScrollAccumVp = 0;
    if (nextActive) {
      this.showSecondaryStrip = false;
      this.showFloorNavigator = false;
      if (this.isWideSplit && !this.feedCollapsed) {
        this.wasFeedCollapsedBeforeImmersive = true;
        this.onSetFeedCollapsedForImmersive(true);
      }
    } else if (this.wasFeedCollapsedBeforeImmersive) {
      this.wasFeedCollapsedBeforeImmersive = false;
      if (this.feedCollapsed) {
        this.onSetFeedCollapsedForImmersive(false);
      }
    }
  }

  private hasLotteryReplyCostHint(): boolean {
    if (this.detail === null || this.detail.archetype === 'private_message') {
      return false;
    }
    return LinuxDoSiteRules.requiresTopicCostConfirmation(this.detail.tags);
  }

  private syncPostDataSource(): void {
    const posts: PostItem[] = this.filteredDisplayPosts();
    const activePalette: LinDoPalette = this.readerPalette();
    const nextPrevMap: Map<number, number> = new Map<number, number>();
    const entries: ReaderPostRowEntry[] = [];
    for (let i = 0; i < posts.length; i++) {
      const p: PostItem = posts[i];
      const prevNum: number = i > 0 ? posts[i - 1].postNumber : 0;
      nextPrevMap.set(p.postNumber, prevNum);
      entries.push(new ReaderPostRowEntry(this.postRenderKey(p, activePalette, prevNum), p));
    }
    this.prevPostNumberByNumber = nextPrevMap;
    this.postDataSource.sync(entries);
  }

  private onAppForegroundChanged(): void {
    if (this.disposed) {
      return;
    }
    if (!this.appInForeground || !this.paneActive) {
      this.flushTimingsNow(true);
      // A retained ArkUI List need not emit onScrollIndex again on resume.
      this.lastReadingTickMs = 0;
      this.stopTimingLoop();
    } else {
      const nowMs: number = Date.now();
      this.lastReadingTickMs = nowMs;
      this.lastScrolledAtMs = nowMs;
      TopicTimingsQueue.syncOwner(this.isLoggedIn, this.currentUsername);
      this.startTimingLoop();
      TopicTimingsQueue.drain();
    }
  }

  private normalizeFilterModeInput(raw: string): 'all' | 'summary' | 'only_op' | 'only_me' {
    if (raw === 'summary') {
      return 'summary';
    }
    if (raw === 'only_op' || raw === 'op_only') {
      return 'only_op';
    }
    if (raw === 'only_me') {
      return 'only_me';
    }
    return 'all';
  }

  /**
   * 恢复多帖标签页的初始筛选模式，并校验当前 `detail` 是否与目标筛选一致：
   * - 若传入的是已缓存的筛选视图，直接 0ms 同步 `filterMode`；
   * - 若传入的是未筛选全量视图（例如来自 `topicDetailUiCache` 或新拉取），保留 `cachedAllDetail` 并自动切换至目标筛选，
   *   杜绝「筛选胶囊显示只看楼主/精选，正文却渲染全部楼层且丢失 `cachedAllDetail`」的不一致。
   */
  private applyInitialFilterModeForDetail(detail: TopicDetail | null): void {
    const requested: 'all' | 'summary' | 'only_op' | 'only_me' = this.normalizeFilterModeInput(this.initialFilterMode);
    if (detail === null || requested === 'all') {
      this.filterMode = 'all';
      this.cachedAllDetail = detail;
      return;
    }
    if (requested === 'only_op' || requested === 'only_me') {
      const targetUserLower: string = requested === 'only_op'
        ? detail.opUsername.trim().toLowerCase()
        : this.currentUsername.trim().toLowerCase();
      if (requested === 'only_me' && (!this.isLoggedIn || targetUserLower.length === 0)) {
        this.filterMode = 'all';
        this.cachedAllDetail = detail;
        return;
      }
      let hasNonTargetPost: boolean = false;
      if (targetUserLower.length > 0) {
        for (let i = 0; i < detail.posts.length; i++) {
          if (detail.posts[i].postNumber > 1 && detail.posts[i].username.trim().toLowerCase() !== targetUserLower) {
            hasNonTargetPost = true;
            break;
          }
        }
      }
      if (hasNonTargetPost) {
        this.filterMode = 'all';
        this.cachedAllDetail = detail;
        const tidSnap: number = detail.id;
        this.scheduleSafeTimeout(() => {
          if (!this.disposed && this.detail !== null && this.detail.id === tidSnap && this.filterMode === 'all') {
            this.switchFilterMode(requested);
          }
        }, 0);
        return;
      }
      this.filterMode = requested;
      this.cachedAllDetail = null;
      return;
    }
    if (!detail.hasSummary) {
      this.filterMode = 'all';
      this.cachedAllDetail = detail;
      return;
    }
    const looksUnfiltered: boolean = detail.postsCount > 1 &&
      (detail.streamIds.length >= detail.postsCount || detail.posts.length >= detail.postsCount);
    if (looksUnfiltered) {
      this.filterMode = 'all';
      this.cachedAllDetail = detail;
      const tidSnap: number = detail.id;
      this.scheduleSafeTimeout(() => {
        if (!this.disposed && this.detail !== null && this.detail.id === tidSnap && this.filterMode === 'all') {
          this.switchFilterMode('summary');
        }
      }, 0);
      return;
    }
    this.filterMode = 'summary';
    this.cachedAllDetail = null;
  }

  private currentFirstItemScrollOffsetVp(): number {
    try {
      const rect: RectResult = this.listScroller.getItemRect(Math.max(0, this.firstVisibleIdx));
      return rect.y < 0 ? Math.round(-rect.y) : 0;
    } catch (_err) {
      return 0;
    }
  }

  private emitOpenTopicStateNow(explicitTopicId?: number): void {
    const tid: number = explicitTopicId !== undefined
      ? explicitTopicId
      : (this.detail !== null ? this.detail.id : 0);
    if (tid <= 0) {
      return;
    }
    this.onOpenTopicStateChanged(
      tid,
      Math.max(0, this.firstVisibleIdx),
      this.currentFirstItemScrollOffsetVp(),
      this.filterMode
    );
  }

  private restoreSavedScrollPosition(topicIdSnap: number, savedIndex: number, savedOffset: number): void {
    const clampedIdx: number = Math.max(0, savedIndex);
    const clampedOffset: number = Math.max(0, savedOffset);
    const settleSnap: number = ++this.scrollSettleSeq;
    this.armSuppressAutoLoadEarlier(1000);
    const applyRestore = (): void => {
      if (this.disposed || settleSnap !== this.scrollSettleSeq || this.detail === null || this.detail.id !== topicIdSnap) {
        return;
      }
      try {
        if (clampedOffset > 0) {
          this.listScroller.scrollToIndex(
            clampedIdx,
            false,
            ScrollAlign.START,
            { extraOffset: LengthMetrics.vp(-clampedOffset) }
          );
        } else {
          this.listScroller.scrollToIndex(clampedIdx, false, ScrollAlign.START);
        }
      } catch (_err) {
        // ignore if List scroller is not yet bound
      }
    };
    this.scheduleSafeTimeout(() => {
      applyRestore();
    }, 0);
    this.scheduleSafeTimeout(() => {
      applyRestore();
      if (settleSnap === this.scrollSettleSeq && this.detail !== null && this.detail.id === topicIdSnap) {
        this.floorPersistReady = true;
      }
    }, 120);
  }

  private markUserScrolled(): void {
    this.lastScrolledAtMs = Date.now();
  }

  private markLiveReplyActive(): void {
    this.livePollIdleEmptyPolls = 0;
    this.livePollActiveUntilMs = Date.now() + TopicDetailView.LIVE_POLL_ACTIVE_WINDOW_MS;
  }

  private emitDetailMutation(
    updated: TopicDetail,
    mutateCachedAll?: (all: TopicDetail) => TopicDetail
  ): void {
    if (this.disposed) {
      return;
    }
    const isFiltered: boolean = this.filterMode !== 'all';
    if (!isFiltered) {
      this.cachedAllDetail = updated;
      this.onDetailUpdated(updated, false);
      return;
    }
    if (mutateCachedAll !== undefined && this.cachedAllDetail !== null && this.cachedAllDetail.id === updated.id) {
      this.cachedAllDetail = mutateCachedAll(this.cachedAllDetail);
    }
    this.expectingFilterPropEcho = true;
    this.onDetailUpdated(updated, true);
  }

  private resolveTopicExpandedImages(imgs: RichImageItem[], imgIdx: number): void {
    if (imgs.length !== 1 || this.detail === null || this.detail.posts.length <= 1) {
      this.onOpenImages(imgs, imgIdx);
      return;
    }
    const clicked: RichImageItem = imgs[0];
    const clickedFull: string = clicked.resolvedFullUrl();
    const collected: RichImageItem[] = [];
    const seen: Set<string> = new Set<string>();
    const posts: PostItem[] = this.detail.posts;
    for (let i = 0; i < posts.length; i++) {
      const html: string = posts[i].cookedHtml;
      if (html.length === 0 || html.toLowerCase().indexOf('<img') < 0) {
        continue;
      }
      const postImgs: RichImageItem[] = extractAllGalleryImages(parseDiscourseCooked(html));
      for (let j = 0; j < postImgs.length; j++) {
        const item: RichImageItem = postImgs[j];
        const key: string = item.resolvedFullUrl();
        if (key.length > 0 && !seen.has(key)) {
          seen.add(key);
          collected.push(item);
        }
      }
    }
    if (collected.length <= 1) {
      this.onOpenImages(imgs, imgIdx);
      return;
    }
    let foundIdx: number = -1;
    for (let k = 0; k < collected.length; k++) {
      if (collected[k].resolvedFullUrl() === clickedFull || collected[k].url === clicked.url) {
        foundIdx = k;
        break;
      }
    }
    if (foundIdx < 0) {
      this.onOpenImages(imgs, imgIdx);
      return;
    }
    this.onOpenImages(collected, foundIdx);
  }

  private openExternalOrSpecialUrl(url: string): void {
    const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(url, false, '');
    if (spec !== null) {
      this.onOpenInWeb(url, spec.title, spec.compactSheet);
      return;
    }
    this.onOpenInWeb(url, '网页浏览', LinuxDoSiteRules.isCompactBrowseWebUrl(url));
  }

  private armSuppressAutoLoadEarlier(durationMs: number = 1000): void {
    this.suppressAutoLoadEarlierUntilMs = Math.max(this.suppressAutoLoadEarlierUntilMs, Date.now() + durationMs);
  }

  private seedAlreadyReadPosts(detail: TopicDetail | null): void {
    this.alreadyReadPosts.clear();
    if (detail === null) {
      return;
    }
    const lastRead: number = detail.lastReadPostNumber;
    for (let i = 0; i < detail.posts.length; i++) {
      const p: PostItem = detail.posts[i];
      if (p.isRead || (lastRead > 0 && p.postNumber <= lastRead)) {
        this.alreadyReadPosts.add(p.postNumber);
      }
    }
  }

  private dismissResumedBanner(): void {
    if (this.resumedBannerTimerId >= 0) {
      clearTimeout(this.resumedBannerTimerId);
      this.resumedBannerTimerId = -1;
    }
    this.showResumedBanner = false;
  }

  private syncResumedBannerFromProps(): void {
    if (this.resumedBannerTimerId >= 0) {
      clearTimeout(this.resumedBannerTimerId);
      this.resumedBannerTimerId = -1;
    }
    if (this.resumedFromHistory && !this.scrollToPostFocusFooter && this.resumedFloor > 1 && this.detail !== null) {
      this.resumedBannerFloor = this.resumedFloor;
      this.showResumedBanner = true;
      this.resumedBannerTimerId = setTimeout(() => {
        this.resumedBannerTimerId = -1;
        this.showResumedBanner = false;
      }, 4200);
    } else {
      this.showResumedBanner = false;
      this.resumedBannerFloor = 0;
    }
  }

  private onResumedBannerPropsChanged(): void {
    this.syncResumedBannerFromProps();
  }

  private recordCurrentReadingFloor(floor: number, flushImmediately: boolean = false, explicit: boolean = false): void {
    if (this.detail === null || this.loading || this.filterMode !== 'all' || this.detail.posts.length === 0) {
      return;
    }
    if (!flushImmediately && !this.floorPersistReady) {
      return;
    }
    const normalized: number = Math.max(1, Math.floor(floor));
    this.onReadingFloorChanged(this.detail.id, normalized);
    if (!this.rememberReadingFloor) {
      return;
    }
    // LD-225: Never record a passive floor 1 from initial mount / layout settle timers;
    // only persist floor 1 when the user explicitly scrolled or jumped back to top.
    const explicitTop: boolean = explicit || this.userScrolledTopic;
    if (normalized <= 1 && !explicitTop) {
      return;
    }
    const changed: boolean = TopicLastViewedFloorStore.record(this.detail.id, normalized, explicitTop);
    if (flushImmediately) {
      if (this.floorPersistTimerId >= 0) {
        clearTimeout(this.floorPersistTimerId);
        this.floorPersistTimerId = -1;
      }
      TopicLastViewedFloorStore.flushPendingPersist();
      return;
    }
    if (changed) {
      if (this.floorPersistTimerId >= 0) {
        clearTimeout(this.floorPersistTimerId);
      }
      this.floorPersistTimerId = setTimeout(() => {
        this.floorPersistTimerId = -1;
        TopicLastViewedFloorStore.flushPendingPersist();
      }, 450);
    }
  }

  private findLoadedOpPost(): PostItem | null {
    if (this.detail !== null) {
      for (let i = 0; i < this.detail.posts.length; i++) {
        if (this.detail.posts[i].postNumber === 1) {
          return this.detail.posts[i];
        }
      }
    }
    if (this.cachedAllDetail !== null && this.detail !== null && this.cachedAllDetail.id === this.detail.id) {
      for (let i = 0; i < this.cachedAllDetail.posts.length; i++) {
        if (this.cachedAllDetail.posts[i].postNumber === 1) {
          return this.cachedAllDetail.posts[i];
        }
      }
    }
    return null;
  }

  private canShowQuickEditOp(): boolean {
    if (this.detail === null || !this.isLoggedIn || this.detail.archived) {
      return false;
    }
    const me: string = this.currentUsername.trim().toLowerCase();
    const op: string = this.detail.opUsername.trim().toLowerCase();
    if (me.length === 0 || op.length === 0 || me !== op) {
      return false;
    }
    const opPost: PostItem | null = this.findLoadedOpPost();
    if (opPost !== null) {
      return opPost.canEdit;
    }
    return this.detail.canEditTopic || this.detail.streamIds.length > 0;
  }

  private async triggerQuickEditOp(): Promise<void> {
    if (this.detail === null || this.loadingOpForEdit) {
      return;
    }
    const loadedOp: PostItem | null = this.findLoadedOpPost();
    if (loadedOp !== null) {
      if (loadedOp.canEdit) {
        this.onOpenComposerEdit(loadedOp);
      } else {
        this.onToast('主贴暂不可编辑');
      }
      return;
    }
    const topicIdSnap: number = this.detail.id;
    this.loadingOpForEdit = true;
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(topicIdSnap, 1, '', false, false);
    if (this.disposed) {
      return;
    }
    this.loadingOpForEdit = false;
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      let fetchedOp: PostItem | null = null;
      for (let i = 0; i < res.data.posts.length; i++) {
        if (res.data.posts[i].postNumber === 1) {
          fetchedOp = res.data.posts[i];
          break;
        }
      }
      if (fetchedOp !== null && fetchedOp.canEdit) {
        this.onOpenComposerEdit(fetchedOp);
      } else {
        this.onToast('主贴暂不可编辑');
      }
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '拉取主贴失败');
    }
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.lastResetTopicId = this.detail !== null ? this.detail.id : 0;
    this.floorPersistReady = false;
    this.userScrolledTopic = false;
    this.lastScrolledAtMs = Date.now();
    TopicTimingsQueue.syncOwner(this.isLoggedIn, this.currentUsername);
    this.applyInitialFilterModeForDetail(this.detail);
    if (this.detail !== null) {
      this.pmArchivedLocal = this.detail.archived;
      this.seedAlreadyReadPosts(this.detail);
    }
    this.syncPostDataSource();
    this.syncResumedBannerFromProps();
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleReaderBackPress(), 20);
    if (this.appInForeground) {
      this.startTimingLoop();
    }
    const hasPendingScrollTarget: boolean = this.scrollToPostSeq > 0 &&
      this.scrollToPostSeq !== this.lastHandledScrollSeq &&
      (this.scrollToPostNumber > 0 || this.scrollToPostAlignTail);
    if (hasPendingScrollTarget) {
      this.armSuppressAutoLoadEarlier(1000);
      this.scheduleExecuteScrollRequest();
    } else {
      if (this.scrollToPostSeq > 0) {
        this.lastHandledScrollSeq = this.scrollToPostSeq;
      }
      if (this.highlightedPostNumber > 1) {
        this.armSuppressAutoLoadEarlier(1000);
        this.scrollToHighlightedFloorIfNeeded(false);
      } else if (this.detail !== null && (this.initialScrollIndex > 0 || this.initialScrollOffset > 0)) {
        this.restoreSavedScrollPosition(this.detail.id, this.initialScrollIndex, this.initialScrollOffset);
      } else {
        const initTid: number = this.lastResetTopicId;
        const settleSnap: number = this.scrollSettleSeq;
        this.scheduleSafeTimeout(() => {
          if (settleSnap === this.scrollSettleSeq && (initTid === 0 || (this.detail !== null && this.detail.id === initTid))) {
            this.floorPersistReady = true;
          }
        }, 350);
      }
    }
  }

  private titleCapsule(): TitleGlass {
    const background = this.palette.isLightweight ? this.palette.elevatedCardSurface :
      (this.palette.isDark ? '#C7101217' : '#CCFAFBFD');
    return new TitleGlass(this.palette, background, { width: 0.65, color: this.palette.hairline },
      { radius: 8, color: this.palette.isDark ? '#33000000' : '#0F0F172A', offsetX: 0, offsetY: 2 });
  }

  @Builder
  private titleCapsuleBackground(height: number, radius: number) {
    GlassTitleBar({
      palette: this.palette,
      heightVp: height,
      radius: radius,
      surfaceColor: this.palette.isLightweight ? this.palette.elevatedCardSurface :
        (this.palette.isDark ? '#C7101217' : '#CCFAFBFD'),
      surfaceBorder: { width: 0.65, color: this.palette.hairline },
      surfaceShadow: { radius: 10, color: this.palette.isDark ? '#40000000' : '#120F172A', offsetX: 0, offsetY: 2 }
    })
  }

  private topBarClearanceVp(): number {
    const fallback: number = 42 + (this.keepOpenTopics && this.openTopics.length > 0 ? 56 : 0);
    return this.topAvoidVp + 12 + Math.max(this.measuredTopBarHeightVp, fallback);
  }

  private controlsBottomVp(): number {
    return readerControlsBottomVp(this.bottomAvoidVp, this.stackedDockVp);
  }

  private viewportBottomVp(): number {
    return readerViewportBottomVp(this.controlsBottomVp(), this.measuredReaderActionsHeightVp,
      this.dockClearanceVp, this.keyboardHeightVp > 0);
  }

  private listStartOffsetVp(): number {
    const rawStart: number = this.detail !== null ? this.topBarClearanceVp() : 0;
    const rawEnd: number = this.detail !== null ? this.viewportBottomVp() : 0;
    if (this.measuredPaneHeightVp > 0 && rawStart + rawEnd > this.measuredPaneHeightVp * 0.78) {
      const scale: number = (this.measuredPaneHeightVp * 0.78) / Math.max(1, rawStart + rawEnd);
      return Math.max(0, Math.floor(rawStart * scale));
    }
    return Math.max(0, rawStart);
  }

  private listEndOffsetVp(): number {
    const rawStart: number = this.detail !== null ? this.topBarClearanceVp() : 0;
    const rawEnd: number = this.detail !== null ? this.viewportBottomVp() : 0;
    if (this.measuredPaneHeightVp > 0 && rawStart + rawEnd > this.measuredPaneHeightVp * 0.78) {
      const scale: number = (this.measuredPaneHeightVp * 0.78) / Math.max(1, rawStart + rawEnd);
      return Math.max(0, Math.floor(rawEnd * scale));
    }
    return Math.max(0, rawEnd);
  }

  private usesTwoActionRows(): boolean {
    const paneWidth: number = this.measuredPaneWidthVp > 0 ? this.measuredPaneWidthVp : this.paneWidthVp;
    return paneWidth < 336;
  }

  private notifyModalOverlayState(): void {
    const active: boolean = this.showFloorNavigator ||
      this.showPmMembers || this.showNotifDialog ||
      this.showTocDialog ||
      this.showImmersiveTypographySheet ||
      this.showTopicExportSheet ||
      this.confirmUnbookmarkTopic ||
      this.pendingDeletePost !== null ||
      this.revisionsPost !== null ||
      this.reactionUsersPost !== null ||
      this.bookmarkEditorTarget !== null ||
      this.flagPost !== null ||
      this.inspectedBadge !== null;
    this.onModalOverlayChanged(active);
  }

  private readerPalette(): LinDoPalette {
    if (this.memoReaderBasePalette !== this.palette ||
      this.memoReaderActive !== this.immersiveReaderActive ||
      this.memoReaderPaperMode !== this.readerPaperMode) {
      this.memoReaderBasePalette = this.palette;
      this.memoReaderActive = this.immersiveReaderActive;
      this.memoReaderPaperMode = this.readerPaperMode;
      this.memoReaderPalette = applyImmersivePaperPalette(this.palette, this.immersiveReaderActive, this.readerPaperMode);
    }
    return this.memoReaderPalette;
  }

  private effectiveHorizontalInsetVp(): number {
    const availW: number = this.measuredPaneWidthVp > 0 ? this.measuredPaneWidthVp : this.paneWidthVp;
    return computeImmersiveHorizontalInsetVp(availW, 0, this.immersiveReaderActive, this.readerWidthMode);
  }

  private firstReplyFloorNumber(): number {
    const posts: PostItem[] = this.filteredDisplayPosts();
    for (let i = 0; i < posts.length; i++) {
      if (posts[i].postNumber > 1 && posts[i].postType === 1) {
        return posts[i].postNumber;
      }
    }
    for (let i = 0; i < posts.length; i++) {
      if (posts[i].postNumber > 1) {
        return posts[i].postNumber;
      }
    }
    return 2;
  }

  private shouldShowJumpToFirstComment(): boolean {
    const availW: number = this.measuredPaneWidthVp > 0 ? this.measuredPaneWidthVp : this.paneWidthVp;
    return availW >= 560 &&
      !this.loading &&
      this.detail !== null &&
      this.detail.posts.length > 0 &&
      this.errorMessage.length === 0 &&
      !this.challengeRequired &&
      this.displayReadingFloor === 1 &&
      this.returnFloorNumber <= 0 &&
      !this.showResumedBanner &&
      this.totalFloorCount() >= 2;
  }

  private shouldShowMiniTimeline(): boolean {
    const availW: number = this.measuredPaneWidthVp > 0 ? this.measuredPaneWidthVp : this.paneWidthVp;
    return availW >= 820 &&
      this.flatPostStreamLayout &&
      !this.immersiveReaderActive &&
      this.detail !== null &&
      this.detail.posts.length > 0;
  }

  private timelineCreatedAtText(): string {
    if (this.detail === null) {
      return '';
    }
    if (this.detail.topicMap !== null && this.detail.topicMap.createdAtIso.trim().length > 0) {
      return this.detail.topicMap.createdAtIso;
    }
    const op: PostItem | null = this.findLoadedOpPost();
    return op !== null ? op.createdAtIso : '';
  }

  private timelineLastPostedAtText(): string {
    if (this.detail === null) {
      return '';
    }
    if (this.detail.topicMap !== null && this.detail.topicMap.lastPostedAtIso.trim().length > 0) {
      return this.detail.topicMap.lastPostedAtIso;
    }
    const posts: PostItem[] = this.detail.posts;
    return posts.length > 0 ? posts[posts.length - 1].createdAtIso : '';
  }

  private onKeyboardHeightChanged(): void {
    if (this.keyboardHeightVp > 0) {
      this.onActionsWidthChange(0);
      this.measuredReaderActionsHeightVp = 0;
    }
  }

  private onScrollRequestChanged(): void {
    this.scheduleExecuteScrollRequest();
  }

  private scheduleExecuteScrollRequest(): void {
    const seqSnap: number = this.scrollToPostSeq;
    if (seqSnap <= 0 || seqSnap === this.lastHandledScrollSeq) {
      return;
    }
    this.scheduleSafeTimeout(() => {
      if (this.scrollToPostSeq === seqSnap && this.scrollToPostSeq !== this.lastHandledScrollSeq) {
        this.executeScrollRequest();
      }
    }, 0);
  }

  private executeScrollRequest(): void {
    if (this.disposed || this.detail === null || this.scrollToPostSeq <= 0 || this.scrollToPostSeq === this.lastHandledScrollSeq) {
      return;
    }
    this.lastHandledScrollSeq = this.scrollToPostSeq;
    const alignTail: boolean = this.scrollToPostAlignTail;
    const focusFooter: boolean = this.scrollToPostFocusFooter;
    const lastLoadedFloor: number = this.detail.posts.length > 0
      ? this.detail.posts[this.detail.posts.length - 1].postNumber
      : 1;
    const maxKnownFloor: number = Math.max(this.totalFloorCount(), lastLoadedFloor);
    const rawTarget: number = this.scrollToPostNumber > 0
      ? this.scrollToPostNumber
      : (alignTail ? maxKnownFloor : 0);
    if (rawTarget <= 0) {
      const tidSnap: number = this.detail.id;
      const settleSnap: number = ++this.scrollSettleSeq;
      try {
        this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
      } catch (_err) {
        // ignore if List scroller is not yet bound
      }
      this.scheduleSafeTimeout(() => {
        if (settleSnap === this.scrollSettleSeq && this.detail !== null && this.detail.id === tidSnap) {
          this.floorPersistReady = true;
        }
      }, 320);
      return;
    }
    const targetFloor: number = rawTarget >= 999999
      ? maxKnownFloor
      : Math.max(1, rawTarget);
    this.armSuppressAutoLoadEarlier(1000);
    if (alignTail) {
      this.markLiveReplyActive();
    }
    if (alignTail && this.filterMode !== 'all') {
      this.filterMode = 'all';
      if (this.cachedAllDetail !== null && this.cachedAllDetail.id === this.detail.id) {
        const mergedAllPosts: PostItem[] = this.mergePostsInOrder(this.cachedAllDetail.posts, this.detail.posts);
        const mergedStream: number[] = this.detail.streamIds.length >= this.cachedAllDetail.streamIds.length
          ? this.detail.streamIds
          : this.cachedAllDetail.streamIds;
        const mergedDetail: TopicDetail = this.cloneDetailWithStream(
          this.cachedAllDetail,
          mergedAllPosts,
          mergedStream,
          Math.max(this.cachedAllDetail.highestPostNumber, this.detail.highestPostNumber),
          Math.max(this.cachedAllDetail.postsCount, this.detail.postsCount)
        );
        this.cachedAllDetail = mergedDetail;
        this.onDetailUpdated(mergedDetail);
      } else {
        this.refreshTopicInPlace(false);
      }
    }
    this.lastAutoScrolledHighlightKey = this.detail.id.toString() + ':' + targetFloor.toString();
    this.autoExpandInlineParentForFloor(targetFloor);
    if (this.scrollToLoadedFloor(targetFloor, alignTail, !alignTail && !focusFooter, focusFooter)) {
      this.scheduleHighlightAutoClear(targetFloor);
    } else {
      this.jumpToFloor(targetFloor, 0, alignTail, focusFooter);
    }
  }

  private onHighlightedFloorChanged(): void {
    this.syncPostDataSource();
    this.scrollToHighlightedFloorIfNeeded(true);
  }

  private scrollToHighlightedFloorIfNeeded(animateIfLoaded: boolean): void {
    if (this.detail === null || this.highlightedPostNumber <= 1) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const targetFloor: number = this.highlightedPostNumber;
    const key: string = topicIdSnap.toString() + ':' + targetFloor.toString();
    if (key === this.lastAutoScrolledHighlightKey) {
      return;
    }
    this.lastAutoScrolledHighlightKey = key;
    if (!this.scrollToLoadedFloor(targetFloor, false, animateIfLoaded)) {
      this.jumpToFloor(targetFloor, 0, false);
    }
  }

  /**
   * 动态高度 ArkUI List 精准楼层落位（修复发评/回复/跳楼偏位与顶栏遮挡）：
   * - 列表视口从顶部工具栏下方开始，使用 `ScrollAlign.START` 落位；
   * - 发评/回复 (`alignTail = true`) 与远距离跳楼 (`dist > 4`) 执行多阶段动态高度校准（等待编辑器/键盘收起与富文本/图片测量完成），
   *   并在用户手指触碰列表 (`TouchType.Down`) 时立即取消后续校准，绝不与用户手势抢滚动。
   */
  private scrollToLoadedFloor(
    targetFloor: number,
    alignTail: boolean,
    preferSmooth: boolean,
    focusFooter: boolean = false,
    allowNearestFallback: boolean = false
  ): boolean {
    if (this.disposed || this.detail === null || this.detail.posts.length === 0) {
      return false;
    }
    const topicIdSnap: number = this.detail.id;
    let foundIdx: number = -1;
    for (let i = 0; i < this.detail.posts.length; i++) {
      if (this.detail.posts[i].postNumber === targetFloor) {
        foundIdx = i;
        break;
      }
    }
    let resolvedFloor: number = targetFloor;
    if (foundIdx < 0) {
      if (!allowNearestFallback) {
        return false;
      }
      let bestIdx: number = 0;
      let bestDist: number = Math.abs(this.detail.posts[0].postNumber - targetFloor);
      for (let i = 1; i < this.detail.posts.length; i++) {
        const d: number = Math.abs(this.detail.posts[i].postNumber - targetFloor);
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      foundIdx = bestIdx;
      resolvedFloor = this.detail.posts[bestIdx].postNumber;
    }
    const settleSeq: number = ++this.scrollSettleSeq;
    this.armSuppressAutoLoadEarlier(focusFooter ? 1400 : 1000);
    const initialListIdx: number = foundIdx + (this.earlierUnloadedIds().length > 0 ? 2 : 1);
    const dist: number = Math.abs(initialListIdx - this.firstVisibleIdx);

    const applyScroll = (smooth: boolean): void => {
      if (this.disposed || settleSeq !== this.scrollSettleSeq || this.detail === null || this.detail.id !== topicIdSnap) {
        return;
      }
      let liveIdx: number = -1;
      for (let i = 0; i < this.detail.posts.length; i++) {
        if (this.detail.posts[i].postNumber === resolvedFloor) {
          liveIdx = i;
          break;
        }
      }
      if (liveIdx < 0) {
        return;
      }
      const hasEarlier: boolean = this.earlierUnloadedIds().length > 0;
      if (!focusFooter && resolvedFloor === 1 && liveIdx === 0 && !hasEarlier) {
        try {
          this.listScroller.scrollToIndex(0, smooth, ScrollAlign.START);
        } catch (_err) {
          // ignore if List scroller is not yet bound
        }
        return;
      }
      const liveListIdx: number = liveIdx + (hasEarlier ? 2 : 1);
      try {
        if (focusFooter) {
          this.listScroller.scrollToIndex(
            liveListIdx,
            smooth,
            ScrollAlign.END,
            { extraOffset: LengthMetrics.vp(12) }
          );
        } else {
          this.listScroller.scrollToIndex(
            liveListIdx,
            smooth,
            ScrollAlign.START
          );
        }
      } catch (_err) {
        // ignore if List scroller is not yet bound
      }
    };

    if (focusFooter) {
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
      }, 48);
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
      }, 260);
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
      }, 620);
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
        if (settleSeq === this.scrollSettleSeq && this.detail !== null && this.detail.id === topicIdSnap) {
          this.floorPersistReady = true;
        }
      }, 1120);
    } else if (alignTail) {
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
      }, 48);
      this.scheduleSafeTimeout(() => {
        applyScroll(true);
      }, 220);
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
        if (settleSeq === this.scrollSettleSeq && this.detail !== null && this.detail.id === topicIdSnap) {
          this.floorPersistReady = true;
        }
      }, 420);
    } else if (preferSmooth && dist <= 4) {
      applyScroll(true);
      this.scheduleSafeTimeout(() => {
        if (settleSeq === this.scrollSettleSeq && this.detail !== null && this.detail.id === topicIdSnap) {
          if (!this.visibleFloors.includes(resolvedFloor)) {
            applyScroll(false);
          }
          this.floorPersistReady = true;
        }
      }, 200);
    } else {
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
      }, 48);
      this.scheduleSafeTimeout(() => {
        applyScroll(false);
        if (settleSeq === this.scrollSettleSeq && this.detail !== null && this.detail.id === topicIdSnap) {
          this.floorPersistReady = true;
        }
      }, 180);
    }
    return true;
  }

  aboutToDisappear(): void {
    if (this.wasFeedCollapsedBeforeImmersive) {
      this.wasFeedCollapsedBeforeImmersive = false;
      if (this.feedCollapsed) {
        this.onSetFeedCollapsedForImmersive(false);
      }
    }
    this.setReaderScrolling(false);
    this.emitOpenTopicStateNow();
    this.disposed = true;
    this.refreshReqSeq += 1;
    this.filterReqSeq += 1;
    this.jumpReqSeq += 1;
    this.refreshNoticeSeq += 1;
    this.tailFeedbackSeq += 1;
    this.highlightClearSeq += 1;
    this.scrollSettleSeq += 1;
    this.pullRefreshSafetySeq += 1;
    this.clearAllPendingTimers();
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.dismissResumedBanner();
    if (this.floorPersistTimerId >= 0) {
      clearTimeout(this.floorPersistTimerId);
      this.floorPersistTimerId = -1;
    }
    TopicLastViewedFloorStore.flushPendingPersist();
    this.stopTimingLoop();
    this.flushTimingsNow(true);
    this.onActionsWidthChange(0);
    this.onModalOverlayChanged(false);
  }

  private handleReaderBackPress(): boolean {
    if (this.pendingDeletePost !== null && !this.deletePostBusy) {
      this.pendingDeletePost = null;
      return true;
    }
    if (this.confirmUnbookmarkTopic) {
      this.confirmUnbookmarkTopic = false;
      return true;
    }
    if (this.flagPost !== null) {
      this.flagPost = null;
      return true;
    }
    if (this.bookmarkEditorTarget !== null) {
      this.bookmarkEditorTarget = null;
      return true;
    }
    if (this.reactionUsersPost !== null) {
      this.reactionUsersPost = null;
      return true;
    }
    if (this.revisionsPost !== null) {
      this.revisionsPost = null;
      return true;
    }
    if (this.inspectedBadge !== null) {
      this.inspectedBadge = null;
      return true;
    }
    if (this.showTopicExportSheet) {
      this.showTopicExportSheet = false;
      return true;
    }
    if (this.showImmersiveTypographySheet) {
      this.showImmersiveTypographySheet = false;
      return true;
    }
    if (this.showTocDialog) {
      this.showTocDialog = false;
      return true;
    }
    if (this.showPmMembers) {
      this.closePmMembers();
      return true;
    }
    if (this.showNotifDialog) {
      this.showNotifDialog = false;
      return true;
    }
    if (this.showFloorNavigator) {
      this.showFloorNavigator = false;
      return true;
    }
    if (this.showSearchStrip) {
      inputMethod.getController().stopInputSession().catch(() => {});
      this.showSearchStrip = false;
      this.searchKeyword = '';
      this.localHighlightFloor = 0;
      return true;
    }
    if (this.showSecondaryStrip) {
      this.showSecondaryStrip = false;
      return true;
    }
    if (this.expandTopBarTitle) {
      this.expandTopBarTitle = false;
      return true;
    }
    return false;
  }

  private onDetailPropChanged(): void {
    this.indexedPosts = null;
    this.indexedStream = null;
    this.indexById.clear();
    this.byFloor.clear();
    this.childrenByFloor.clear();
    this.streamPositions.clear();
    const newId: number = this.detail !== null ? this.detail.id : 0;
    if (newId !== this.lastResetTopicId) {
      if (this.lastResetTopicId > 0) {
        this.emitOpenTopicStateNow(this.lastResetTopicId);
      }
      this.flushTimingsNow(true);
      TopicLastViewedFloorStore.flushPendingPersist();
      this.dismissResumedBanner();
      if (this.floorPersistTimerId >= 0) {
        clearTimeout(this.floorPersistTimerId);
        this.floorPersistTimerId = -1;
      }
      this.floorPersistReady = false;
      this.userScrolledTopic = false;
      this.loadingOpForEdit = false;
      this.lastResetTopicId = newId;
      this.footerTopicTab = 'related';
      this.resetReadingClock(newId, Date.now());
      this.lastScrolledAtMs = Date.now();
      this.livePollFailures = 0;
      this.livePollIdleEmptyPolls = 0;
      this.livePollRetryAtMs = 0;
      this.livePollActiveUntilMs = 0;
      this.livePollStoppedForAuth = false;
      this.seedAlreadyReadPosts(this.detail);
      this.syncResumedBannerFromProps();
      this.lastAutoScrolledHighlightKey = '';
      this.expectingFilterPropEcho = false;
      this.applyInitialFilterModeForDetail(this.detail);
      this.filterSwitching = false;
      this.filterReqSeq += 1;
      this.inPlaceRefreshing = false;
      this.pullRefreshing = false;
      this.pullRefreshStatus = RefreshStatus.Inactive;
      this.pullDragPastThreshold = false;
      this.refreshNotice = '';
      this.refreshNoticeSeq += 1;
      this.refreshReqSeq += 1;
      this.loadingEarlier = false;
      this.earlierError = '';
      this.earlierNeedsVerify = false;
      this.loadingLater = false;
      this.laterError = '';
      this.laterNeedsVerify = false;
      this.loadingGapKeys = [];
      this.failedGapKeys = [];
      this.fetchingJumpWindow = false;
      this.jumpReqSeq += 1;
      this.tailRefreshing = false;
      this.tailRefreshFeedback = '';
      this.tailFeedbackSeq += 1;
      this.aiSummaryVisible = false;
      this.aiSummaryLoading = false;
      this.inlineExpandedPostIds = [];
      this.userInlineExpandedIds.clear();
      this.immersiveChromeVisible = true;
      this.immersiveScrollAccumVp = 0;
      this.setImmersiveReaderActive(newId > 0 && this.defaultImmersiveReader);
      this.showImmersiveTypographySheet = false;
      this.showTopicExportSheet = false;
      this.setReaderScrolling(false);
      this.aiSummaryText = '';
      this.aiSummaryRemote = false;
      this.expandTopBarTitle = false;
      this.showSecondaryStrip = false;
      this.showSearchStrip = false;
      this.searchKeyword = '';
      this.searchMatchCursor = 0;
      this.localHighlightFloor = 0;
      this.highlightClearSeq += 1;
      this.scrollSettleSeq += 1;
      this.pullRefreshSafetySeq += 1;
      this.closePmMembers();
      this.showNotifDialog = false;
      this.showFloorNavigator = false;
      this.showTocDialog = false;
      this.confirmUnbookmarkTopic = false;
      this.pendingDeletePost = null;
      this.deletePostBusy = false;
      this.pmArchiveBusy = false;
      this.pmArchivedLocal = this.detail !== null ? this.detail.archived : false;
      this.revisionsPost = null;
      this.reactionUsersPost = null;
      this.bookmarkEditorTarget = null;
      this.scrubPreviewFloor = 0;
      this.flagPost = null;
      this.inspectedBadge = null;
      this.dwellReadFloors = [];
      ReaderDwellReadTracker.resetTopic(newId);
      this.pendingNewReplyCount = 0;
      this.pendingNewReplyFirstFloor = 0;
      this.returnFloorNumber = 0;
      this.visibleFloors = [];
      this.firstVisibleIdx = 0;
      this.visibleBottomFloor = this.detail !== null && this.detail.posts.length > 0
        ? this.detail.posts[0].postNumber
        : 1;
      this.syncDisplayReadingFloor();
      this.suppressAutoLoadEarlierUntilMs = 0;
      if (this.scrollToPostSeq > 0 && this.scrollToPostSeq !== this.lastHandledScrollSeq &&
        (this.scrollToPostNumber > 0 || this.scrollToPostAlignTail)) {
        this.armSuppressAutoLoadEarlier(1000);
        this.scheduleExecuteScrollRequest();
      } else if (this.highlightedPostNumber > 1) {
        if (this.scrollToPostSeq > 0) {
          this.lastHandledScrollSeq = this.scrollToPostSeq;
        }
        this.armSuppressAutoLoadEarlier(1000);
        this.scrollToHighlightedFloorIfNeeded(false);
      } else if (this.detail !== null) {
        if (this.scrollToPostSeq > 0) {
          this.lastHandledScrollSeq = this.scrollToPostSeq;
        }
        if (this.initialScrollIndex > 0 || this.initialScrollOffset > 0) {
          this.restoreSavedScrollPosition(newId, this.initialScrollIndex, this.initialScrollOffset);
        } else {
          const nextId: number = newId;
          const settleSnap: number = this.scrollSettleSeq;
          this.scheduleSafeTimeout(() => {
            if (
              settleSnap === this.scrollSettleSeq &&
              this.detail !== null &&
              this.detail.id === nextId &&
              this.scrollToPostSeq === this.lastHandledScrollSeq &&
              this.highlightedPostNumber <= 1
            ) {
              try {
                this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
              } catch (_err) {
                // ignore if List scroller is not yet bound
              }
            }
            this.scheduleSafeTimeout(() => {
              if (settleSnap === this.scrollSettleSeq && this.detail !== null && this.detail.id === nextId) {
                this.floorPersistReady = true;
              }
            }, 320);
          }, 0);
        }
      }
      if (this.appInForeground && this.detail !== null) {
        this.scheduleNextLivePoll();
      }
      this.syncPostDataSource();
      return;
    }
    if (this.detail === null) {
      this.onActionsWidthChange(0);
    }
    if (this.detail !== null && this.filterMode === 'all') {
      this.expectingFilterPropEcho = false;
      this.cachedAllDetail = this.detail;
      this.pmArchivedLocal = this.detail.archived;
    } else if (this.detail !== null) {
      this.pmArchivedLocal = this.detail.archived;
      if (this.expectingFilterPropEcho) {
        this.expectingFilterPropEcho = false;
      } else if (this.cachedAllDetail !== null && this.cachedAllDetail.id === this.detail.id) {
        const incomingFullStream: boolean = this.detail.streamIds.length > 0 &&
          this.detail.streamIds.length >= this.cachedAllDetail.streamIds.length &&
          this.detail.posts.length >= this.cachedAllDetail.posts.length;
        if (incomingFullStream) {
          this.filterMode = 'all';
          this.cachedAllDetail = this.detail;
        } else {
          const mergedPosts: PostItem[] = this.mergePostsInOrder(this.cachedAllDetail.posts, this.detail.posts);
          const mergedStream: number[] = this.cachedAllDetail.streamIds.slice();
          for (let i = 0; i < this.detail.posts.length; i++) {
            const pid: number = this.detail.posts[i].id;
            if (pid > 0 && mergedStream.indexOf(pid) < 0) {
              mergedStream.push(pid);
            }
          }
          const mirrored: TopicDetail = this.cloneDetailWithStream(
            this.cachedAllDetail,
            mergedPosts,
            mergedStream,
            Math.max(this.cachedAllDetail.highestPostNumber, this.detail.highestPostNumber),
            Math.max(this.cachedAllDetail.postsCount, this.detail.postsCount)
          );
          mirrored.title = this.detail.title;
          mirrored.categoryId = this.detail.categoryId;
          mirrored.categoryName = this.detail.categoryName;
          mirrored.tags = this.detail.tags.slice();
          mirrored.closed = this.detail.closed;
          mirrored.archived = this.detail.archived;
          this.cachedAllDetail = mirrored;
        }
      }
    }
    if (this.detail !== null && this.scrollToPostSeq > 0 && this.scrollToPostSeq !== this.lastHandledScrollSeq) {
      this.armSuppressAutoLoadEarlier(1000);
      this.scheduleExecuteScrollRequest();
    }
    this.syncPostDataSource();
  }

  private resetReadingClock(topicId: number, nowMs: number): void {
    this.timingGeneration = ArkWebApiBridge.shared().getSessionGen();
    this.timingTopicId = topicId;
    this.lastReadingTickMs = this.appInForeground && this.paneActive ? nowMs : 0;
    this.timingFloorDwell.clear();
    this.timingFloorTotals.clear();
    this.lastTimingFlushAtMs = 0;
    this.timingAccumulatedSinceFlushMs = 0;
    this.timingUnreadRushPending = false;
  }

  private accrueVisibleReading(nowMs: number): void {
    const previous: number = this.lastReadingTickMs;
    this.lastReadingTickMs = nowMs;
    if (previous <= 0 || nowMs <= previous || this.timingTopicId <= 0 || this.visibleFloors.length === 0 ||
      (nowMs - this.lastScrolledAtMs) > TopicDetailView.TIMING_PAUSE_UNLESS_SCROLLED_MS) {
      return;
    }
    // Clamp a delayed timer just like Android ScreenTrackEngine. The topic clock runs once for all visible floors.
    const delta: number = Math.min(3000, nowMs - previous);
    this.timingAccumulatedSinceFlushMs += delta;
    for (let i = 0; i < this.visibleFloors.length; i++) {
      const floor: number = this.visibleFloors[i];
      const total: number = this.timingFloorTotals.get(floor) ?? 0;
      const credited: number = Math.min(delta, TopicDetailView.TIMING_MAX_PER_POST_MS - total);
      if (floor <= 0 || credited <= 0) {
        continue;
      }
      this.timingFloorTotals.set(floor, total + credited);
      this.timingFloorDwell.set(floor, (this.timingFloorDwell.get(floor) ?? 0) + credited);
      if (total < TopicDetailView.TIMING_UNREAD_RUSH_DWELL_MS &&
        total + credited >= TopicDetailView.TIMING_UNREAD_RUSH_DWELL_MS &&
        this.detail !== null && this.detail.id === this.timingTopicId && floor > this.detail.lastReadPostNumber) {
        if (!this.dwellReadFloors.includes(floor)) {
          this.dwellReadFloors.push(floor);
          ReaderDwellReadTracker.markFloorRead(this.timingTopicId, floor);
        }
        if (!this.alreadyReadPosts.has(floor)) {
          this.timingUnreadRushPending = true;
        }
      }
    }
  }

  private startTimingLoop(): void {
    this.stopTimingLoop();
    if (this.disposed || !this.appInForeground || !this.paneActive) {
      return;
    }
    this.lastScrolledAtMs = Date.now();
    this.lastReadingTickMs = this.lastScrolledAtMs;
    if (this.detail !== null && this.timingTopicId !== this.detail.id) {
      this.resetReadingClock(this.detail.id, this.lastReadingTickMs);
    }
    this.timingTickTimer = setInterval(() => {
      if (this.disposed || !this.appInForeground || !this.paneActive || this.detail === null || !this.isLoggedIn) {
        return;
      }
      const nowMs: number = Date.now();
      if (this.timingTopicId !== this.detail.id) {
        this.flushTimingsNow(true);
        this.resetReadingClock(this.detail.id, nowMs);
      }
      this.accrueVisibleReading(nowMs);
      const dueIntervalFlush: boolean = this.timingAccumulatedSinceFlushMs >= TopicDetailView.TIMING_FLUSH_INTERVAL_MS;
      const dueUnreadRush: boolean = this.timingUnreadRushPending &&
        (this.lastTimingFlushAtMs <= 0 || (nowMs - this.lastTimingFlushAtMs) >= TopicDetailView.MIN_RUSH_FLUSH_GAP_MS);
      if (dueIntervalFlush || dueUnreadRush) {
        this.flushTimingsNow(false);
      }
      if (TopicTimingsQueue.hasPending()) {
        TopicTimingsQueue.drain();
      }
    }, 1000);

    this.scheduleNextLivePoll();
  }

  private stopTimingLoop(): void {
    if (this.timingTickTimer >= 0) {
      clearInterval(this.timingTickTimer);
      this.timingTickTimer = -1;
    }
    if (this.livePollTimer >= 0) {
      clearTimeout(this.livePollTimer);
      this.livePollTimer = -1;
    }
  }

  private scheduleNextLivePoll(overrideDelayMs?: number): void {
    if (this.livePollTimer >= 0) {
      clearTimeout(this.livePollTimer);
      this.livePollTimer = -1;
    }
    if (this.disposed || !this.appInForeground || !this.paneActive || this.detail === null || this.livePollStoppedForAuth) {
      return;
    }
    const nowMs: number = Date.now();
    const idleMultiplier: number = Math.min(5, this.livePollIdleEmptyPolls + 1);
    const fallbackIdleMs: number = Math.min(
      TopicDetailView.LIVE_POLL_MAX_BACKOFF_MS,
      TopicDetailView.LIVE_POLL_QUIET_MS * idleMultiplier
    );
    const baseCadenceMs: number = nowMs < this.livePollActiveUntilMs
      ? TopicDetailView.LIVE_POLL_ACTIVE_MS
      : fallbackIdleMs;
    const rateRemMs: number = Math.max(0, DiscourseClient.getServerRateLimitUntilMs() - nowMs);
    const cfRemMs: number = Math.max(0, DiscourseClient.getCfBlockUntilMs() - nowMs);
    const retryRemMs: number = Math.max(0, this.livePollRetryAtMs - nowMs);
    const cooldownMs: number = Math.max(rateRemMs, cfRemMs, retryRemMs);
    const waitMs: number = overrideDelayMs !== undefined
      ? Math.max(overrideDelayMs, cooldownMs)
      : Math.max(baseCadenceMs, cooldownMs);
    this.livePollTimer = setTimeout(() => {
      this.livePollTimer = -1;
      if (!this.disposed && this.appInForeground && this.paneActive) {
        this.pollTailUpdates();
      }
    }, Math.max(1000, waitMs));
  }

  private computeLiveTailFloor(detail: TopicDetail): number {
    if (detail.posts.length === 0) {
      return 0;
    }
    const lastPost: PostItem = detail.posts[detail.posts.length - 1];
    if (detail.highestPostNumber > 0) {
      return Math.max(lastPost.postNumber, detail.highestPostNumber);
    }
    if (detail.streamIds.length >= detail.postsCount &&
      detail.streamIds.length > 0 &&
      detail.streamIds[detail.streamIds.length - 1] === lastPost.id) {
      return lastPost.postNumber;
    }
    return 0;
  }

  private cloneDetailWithStream(
    base: TopicDetail,
    posts: PostItem[],
    nextStreamIds: number[],
    nextHighest: number,
    nextPostsCount: number
  ): TopicDetail {
    const cloned: TopicDetail = base.cloneWithPosts(posts);
    cloned.streamIds = nextStreamIds;
    cloned.highestPostNumber = nextHighest;
    cloned.postsCount = nextPostsCount;
    return cloned;
  }

  private showRefreshNoticeBanner(msg: string): void {
    const seq: number = ++this.refreshNoticeSeq;
    this.refreshNotice = msg;
    this.scheduleSafeTimeout(() => {
      if (seq === this.refreshNoticeSeq) {
        this.refreshNotice = '';
      }
    }, 2200);
  }

  private showTailFeedback(msg: string): void {
    const seq: number = ++this.tailFeedbackSeq;
    this.tailRefreshFeedback = msg;
    this.scheduleSafeTimeout(() => {
      if (seq === this.tailFeedbackSeq) {
        this.tailRefreshFeedback = '';
      }
    }, 2500);
  }

  private scheduleHighlightAutoClear(floorNum: number): void {
    const seq: number = ++this.highlightClearSeq;
    this.localHighlightFloor = floorNum;
    this.scheduleSafeTimeout(() => {
      if (seq === this.highlightClearSeq && !this.showSearchStrip) {
        this.localHighlightFloor = 0;
      }
    }, 1600);
  }

  private armPullRefreshSafetyTimer(): void {
    const seq: number = ++this.pullRefreshSafetySeq;
    this.scheduleSafeTimeout(() => {
      if (seq === this.pullRefreshSafetySeq && this.pullRefreshing) {
        this.pullRefreshing = false;
        this.pullRefreshStatus = RefreshStatus.Inactive;
        this.pullDragPastThreshold = false;
      }
    }, 12000);
  }

  private clearPullRefreshState(): void {
    this.pullRefreshSafetySeq += 1;
    this.pullRefreshing = false;
    this.pullRefreshStatus = RefreshStatus.Inactive;
    this.pullDragPastThreshold = false;
  }

  private isPullRefreshingNow(): boolean {
    return this.inPlaceRefreshing ||
      this.pullRefreshing ||
      this.pullRefreshStatus === RefreshStatus.Refresh;
  }

  private isPullOverlayActive(): boolean {
    return this.isPullRefreshingNow() ||
      this.pullRefreshStatus === RefreshStatus.OverDrag ||
      (this.pullRefreshStatus === RefreshStatus.Drag && this.pullDragPastThreshold);
  }

  private pullOverlayLabel(): string {
    if (this.loadingEarlier && this.isPullOverlayActive()) {
      return '正在加载前文';
    }
    if (this.isPullRefreshingNow()) {
      return LinDoCopy.REFRESHING;
    }
    if (this.pullRefreshStatus === RefreshStatus.OverDrag) {
      return this.earlierUnloadedIds().length > 0 ? '松开加载前文' : '松开刷新';
    }
    if (this.pullRefreshStatus === RefreshStatus.Drag) {
      return this.earlierUnloadedIds().length > 0 ? '下拉加载前文' : '下拉刷新';
    }
    return this.refreshNotice;
  }

  @Builder
  private emptyRefreshBuilder() {
    Row().width(1).height(1)
  }

  /**
   * 原地刷新话题（对齐 Android 顶栏刷新 / 下拉刷新，绝不置空 activeTopicDetail 闪屏）。
   */
  private async refreshTopicInPlace(fromPull: boolean): Promise<void> {
    if (this.detail === null) {
      this.clearPullRefreshState();
      this.onReload();
      return;
    }
    if (this.inPlaceRefreshing) {
      this.clearPullRefreshState();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const prevHighest: number = this.detail.highestPostNumber;
    const prevStreamLen: number = this.detail.streamIds.length;
    const prevMode: 'all' | 'summary' | 'only_op' | 'only_me' = this.filterMode;
    const reqSeq: number = ++this.refreshReqSeq;

    this.lastRefreshFailed = false;
    this.inPlaceRefreshing = true;
    if (fromPull) {
      this.pullRefreshing = true;
      this.armPullRefreshSafetyTimer();
    }
    const filterUser: string = prevMode === 'only_op'
      ? this.detail.opUsername
      : (prevMode === 'only_me' ? this.currentUsername.trim() : '');
    const summary: boolean = prevMode === 'summary';
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(topicIdSnap, 0, filterUser, summary);
    if (this.disposed || reqSeq !== this.refreshReqSeq || this.detail === null || this.detail.id !== topicIdSnap) {
      if (!this.disposed) {
        this.inPlaceRefreshing = false;
        this.clearPullRefreshState();
      }
      return;
    }
    this.lastRefreshFailed = !res.ok || res.data === null;
    this.inPlaceRefreshing = false;
    this.clearPullRefreshState();

    if (res.ok && res.data !== null) {
      const fresh: TopicDetail = res.data;
      let nextDetail: TopicDetail = fresh;
      if (prevMode === 'all') {
        const mergedPosts: PostItem[] = this.mergePostsInOrder(this.detail.posts, fresh.posts);
        const mergedStream: number[] = fresh.streamIds.length >= this.detail.streamIds.length
          ? fresh.streamIds
          : this.detail.streamIds;
        nextDetail = this.cloneDetailWithStream(
          fresh,
          mergedPosts,
          mergedStream,
          Math.max(fresh.highestPostNumber, this.detail.highestPostNumber),
          Math.max(fresh.postsCount, this.detail.postsCount)
        );
        this.cachedAllDetail = nextDetail;
      } else {
        if (this.detail.hasSummary && !nextDetail.hasSummary) {
          nextDetail.hasSummary = true;
        }
      }
      this.earlierError = '';
      this.earlierNeedsVerify = false;
      this.laterError = '';
      this.laterNeedsVerify = false;
      this.failedGapKeys = [];
      this.pendingNewReplyCount = 0;
      this.pendingNewReplyFirstFloor = 0;
      this.livePollStoppedForAuth = false;
      this.livePollFailures = 0;
      this.livePollIdleEmptyPolls = 0;
      this.livePollRetryAtMs = 0;
      this.onDetailUpdated(nextDetail, prevMode !== 'all');
      this.scheduleNextLivePoll();

      const addedByStream: number = Math.max(0, nextDetail.streamIds.length - prevStreamLen);
      const addedByFloor: number = Math.max(0, nextDetail.highestPostNumber - prevHighest);
      const added: number = Math.max(addedByStream, addedByFloor);
      this.showRefreshNoticeBanner(added > 0 ? ('已更新，新增 ' + added.toString() + ' 条回复') : '已是最新');
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '刷新失败，请稍后重试');
    }
  }

  /**
   * 列表末尾增量尾刷新（1:1 对齐 Android `TopicTailRefresh`）：
   * 仅获取末尾新增的 `streamIds` 并原位合并，不动已读楼层和滚动位置。
   */
  private async refreshTailIncremental(): Promise<void> {
    if (this.detail === null || this.tailRefreshing || this.filterMode !== 'all') {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const prevLoadedIds: Set<number> = new Set<number>(this.detail.posts.map((p: PostItem) => p.id));
    this.tailRefreshing = true;
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(topicIdSnap, 0, '', false, false, false);
    if (!this.paneActive || this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
      if (!this.disposed) {
        this.tailRefreshing = false;
      }
      return;
    }
    if (!res.ok || res.data === null) {
      this.tailRefreshing = false;
      if (res.challengeRequired) {
        this.onTriggerVerify();
      } else {
        this.showTailFeedback('检查更新失败');
      }
      return;
    }
    const latestStream: number[] = res.data.streamIds;
    const lastLoadedId: number = this.detail.posts.length > 0 ? this.detail.posts[this.detail.posts.length - 1].id : 0;
    const lastLoadedIdx: number = lastLoadedId > 0 ? latestStream.indexOf(lastLoadedId) : -1;
    const newTailIds: number[] = [];
    const scanStart: number = lastLoadedIdx >= 0 ? (lastLoadedIdx + 1) : 0;
    for (let i = scanStart; i < latestStream.length; i++) {
      if (!prevLoadedIds.has(latestStream[i])) {
        newTailIds.push(latestStream[i]);
      }
    }
    const nextHighest: number = Math.max(this.detail.highestPostNumber, res.data.highestPostNumber);
    const nextCount: number = Math.max(this.detail.postsCount, res.data.postsCount);
    if (newTailIds.length === 0) {
      this.tailRefreshing = false;
      this.showTailFeedback('已是最新');
      return;
    }
    const batch: number[] = newTailIds.slice(0, 20);
    const postsRes: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, batch);
    if (!this.paneActive || this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
      if (!this.disposed) {
        this.tailRefreshing = false;
      }
      return;
    }
    this.tailRefreshing = false;
    if (postsRes.ok && postsRes.data !== null && postsRes.data.length > 0) {
      const merged: PostItem[] = this.mergePostsInOrder(this.detail.posts, postsRes.data);
      const updated: TopicDetail = this.cloneDetailWithStream(this.detail, merged, latestStream, nextHighest, nextCount);
      this.cachedAllDetail = updated;
      this.pendingNewReplyCount = 0;
      this.pendingNewReplyFirstFloor = 0;
      this.markLiveReplyActive();
      this.onDetailUpdated(updated);
      this.showTailFeedback('已同步 ' + postsRes.data.length.toString() + ' 条新回复');
    } else if (postsRes.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.showTailFeedback('拉取新回复失败');
    }
  }

  /**
   * 轻量增量新回复轮询（对齐 Android `TopicLiveReplies.kt:31-136` + `TopicTailRefresh.kt`）：
   * - 使用 `/t/{id}/posts.json?post_number={after}` 替代全量 `fetchTopicDetail`；
   * - 静默期 60s / 活跃期 30s 动态节拍，退避跳过 429 与 CF 冷却，错误指数退避最高 300s；
   * - 原位合并新增楼层与 `streamIds`，不破坏已加载窗口与滚动位置。
   */
  private async pollTailUpdates(): Promise<void> {
    if (
      this.disposed ||
      !this.appInForeground || !this.paneActive ||
      this.detail === null ||
      this.loading ||
      this.filterMode !== 'all' ||
      this.livePollInFlight ||
      this.livePollStoppedForAuth
    ) {
      if (!this.disposed && this.appInForeground && this.paneActive && !this.livePollStoppedForAuth) {
        this.scheduleNextLivePoll();
      }
      return;
    }
    const nowMs: number = Date.now();
    if (
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > nowMs ||
      DiscourseClient.getCfBlockUntilMs() > nowMs ||
      this.livePollRetryAtMs > nowMs
    ) {
      this.scheduleNextLivePoll();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const afterFloor: number = this.computeLiveTailFloor(this.detail);
    if (afterFloor <= 0) {
      this.scheduleNextLivePoll();
      return;
    }
    this.livePollInFlight = true;
    let res: ApiResult<PostItem[]>;
    try {
      res = await DiscourseClient.fetchNewTopicReplies(topicIdSnap, afterFloor, true);
    } catch (_err) {
      res = new ApiResult<PostItem[]>(false, null, 0, 'poll_exception');
    }
    this.livePollInFlight = false;
    if (!this.paneActive || this.disposed || this.detail === null || this.detail.id !== topicIdSnap || this.filterMode !== 'all') {
      return;
    }
    if (!res.ok || res.data === null) {
      if (res.challengeRequired || res.authRequired || res.status === 401 || res.status === 403) {
        this.livePollStoppedForAuth = true;
        return;
      }
      const expShift: number = Math.min(3, this.livePollFailures);
      const backoffMs: number = Math.min(
        TopicDetailView.LIVE_POLL_MAX_BACKOFF_MS,
        TopicDetailView.LIVE_POLL_QUIET_MS * (1 << expShift)
      );
      this.livePollFailures += 1;
      const nowAfterMs: number = Date.now();
      const rateRemMs: number = Math.max(0, DiscourseClient.getServerRateLimitUntilMs() - nowAfterMs);
      const cfRemMs: number = Math.max(0, DiscourseClient.getCfBlockUntilMs() - nowAfterMs);
      const nextDelayMs: number = Math.max(backoffMs, rateRemMs, cfRemMs);
      this.livePollRetryAtMs = nowAfterMs + nextDelayMs;
      this.scheduleNextLivePoll(nextDelayMs);
      return;
    }

    this.livePollFailures = 0;
    this.livePollRetryAtMs = 0;

    const currentTailFloor: number = Math.max(afterFloor, this.computeLiveTailFloor(this.detail));
    const knownIds: Set<number> = new Set<number>(this.detail.streamIds);
    for (let i = 0; i < this.detail.posts.length; i++) {
      knownIds.add(this.detail.posts[i].id);
    }
    const fresh: PostItem[] = [];
    for (let i = 0; i < res.data.length; i++) {
      const p: PostItem = res.data[i];
      if ((p.topicId <= 0 || p.topicId === topicIdSnap) && p.id > 0 && p.postNumber > currentTailFloor && !knownIds.has(p.id)) {
        knownIds.add(p.id);
        fresh.push(p);
      }
    }
    if (fresh.length === 0) {
      if (nowMs >= this.livePollActiveUntilMs) {
        this.livePollIdleEmptyPolls = Math.min(4, this.livePollIdleEmptyPolls + 1);
      }
      this.scheduleNextLivePoll();
      return;
    }
    this.livePollIdleEmptyPolls = 0;
    fresh.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);

    const maxLoadedFloor: number = this.detail.posts.length > 0
      ? this.detail.posts[this.detail.posts.length - 1].postNumber
      : 1;
    const maxFreshFloor: number = fresh[fresh.length - 1].postNumber;
    const nextHighest: number = Math.max(this.detail.highestPostNumber, currentTailFloor, maxFreshFloor);
    const freshIds: number[] = [];
    for (let i = 0; i < fresh.length; i++) {
      freshIds.push(fresh[i].id);
    }
    const tailPostsLoaded: boolean = maxLoadedFloor >= currentTailFloor && this.laterUnloadedIds().length === 0;
    const nearTail: boolean =
      tailPostsLoaded &&
      !this.loadingLater &&
      this.visibleBottomFloor >= Math.max(1, maxLoadedFloor - 2);

    if (tailPostsLoaded) {
      const mergedPosts: PostItem[] = this.mergePostsInOrder(this.detail.posts, fresh);
      const nextStream: number[] = this.detail.streamIds.slice();
      for (let i = 0; i < freshIds.length; i++) {
        if (nextStream.indexOf(freshIds[i]) < 0) {
          nextStream.push(freshIds[i]);
        }
      }
      const nextCount: number = Math.max(this.detail.postsCount + fresh.length, nextStream.length);
      const nextUpdated: TopicDetail = this.cloneDetailWithStream(
        this.detail,
        mergedPosts,
        nextStream,
        nextHighest,
        nextCount
      );
      this.cachedAllDetail = nextUpdated;
      if (nearTail) {
        this.markLiveReplyActive();
      } else {
        if (this.pendingNewReplyFirstFloor <= 0) {
          this.pendingNewReplyFirstFloor = fresh[0].postNumber;
        }
        this.pendingNewReplyCount += fresh.length;
      }
      this.onDetailUpdated(nextUpdated);
    } else {
      // 用户仍在浏览前文窗口时，仅在流完整时追加尾部 streamIds，绝不在未加载楼层中间硬插断开楼层
      const canExtendStream: boolean = this.detail.streamIds.length >= this.detail.postsCount;
      const nextStream: number[] = this.detail.streamIds.slice();
      if (canExtendStream) {
        for (let i = 0; i < freshIds.length; i++) {
          if (nextStream.indexOf(freshIds[i]) < 0) {
            nextStream.push(freshIds[i]);
          }
        }
      }
      const nextCount: number = Math.max(this.detail.postsCount, this.detail.streamIds.length) + freshIds.length;
      const updatedShell: TopicDetail = this.cloneDetailWithStream(
        this.detail,
        this.detail.posts,
        nextStream,
        nextHighest,
        nextCount
      );
      if (this.pendingNewReplyFirstFloor <= 0) {
        this.pendingNewReplyFirstFloor = fresh[0].postNumber;
      }
      this.pendingNewReplyCount += fresh.length;
      this.cachedAllDetail = updatedShell;
      this.onDetailUpdated(updatedShell);
    }
    this.scheduleNextLivePoll();
  }

  private flushTimingsNow(force: boolean = false): void {
    if (!ArkWebApiBridge.shared().matchesAccount(this.currentUsername, this.timingGeneration)) {
      return;
    }
    if (TopicTimingsQueue.syncOwner(this.isLoggedIn, this.currentUsername)) {
      this.resetReadingClock(0, Date.now());
    }
    if (!this.isLoggedIn || this.currentUsername.length === 0 || this.timingTopicId <= 0) {
      return;
    }
    if (force && this.lastReadingTickMs > 0) {
      this.accrueVisibleReading(Date.now());
    }
    if (this.timingFloorDwell.size === 0) {
      if (TopicTimingsQueue.hasPending()) {
        TopicTimingsQueue.drain();
      }
      return;
    }
    const nowMs: number = Date.now();
    if (!force && this.lastTimingFlushAtMs > 0 && (nowMs - this.lastTimingFlushAtMs) < TopicDetailView.MIN_RUSH_FLUSH_GAP_MS) {
      return;
    }
    const payload: Map<number, number> = new Map<number, number>();
    const flushedFloors: number[] = [];
    this.timingFloorDwell.forEach((ms: number, floor: number) => {
      if (ms > 0) {
        payload.set(floor, ms);
        flushedFloors.push(floor);
      }
    });
    if (payload.size === 0) {
      return;
    }
    // Only credit active time. Wall time since a prior flush includes background and idle periods.
    TopicTimingsQueue.consolidateBatch(this.timingTopicId, this.timingAccumulatedSinceFlushMs, payload);
    for (let i = 0; i < flushedFloors.length; i++) {
      this.timingFloorDwell.delete(flushedFloors[i]);
      if ((this.timingFloorTotals.get(flushedFloors[i]) ?? 0) >= TopicDetailView.TIMING_UNREAD_RUSH_DWELL_MS) {
        this.alreadyReadPosts.add(flushedFloors[i]);
      }
    }
    this.lastTimingFlushAtMs = nowMs;
    this.timingAccumulatedSinceFlushMs = 0;
    this.timingUnreadRushPending = false;
    TopicTimingsQueue.drain();
  }

  private totalFloorCount(): number {
    if (this.detail === null) {
      return 1;
    }
    return Math.max(1, this.detail.highestPostNumber, this.detail.postsCount);
  }

  private currentReadingFloor(): number {
    if (this.firstVisibleIdx === 0) {
      if (this.detail !== null && this.detail.posts.length > 0 && this.earlierUnloadedIds().length > 0) {
        return this.detail.posts[0].postNumber;
      }
      return 1;
    }
    if (this.visibleBottomFloor > 0) {
      return Math.min(this.totalFloorCount(), this.visibleBottomFloor);
    }
    if (this.detail !== null && this.detail.posts.length > 0) {
      return this.detail.posts[0].postNumber;
    }
    return 1;
  }

  private earlierUnloadedIds(): number[] {
    if (this.detail === null || this.detail.posts.length === 0 || this.filterMode !== 'all') {
      return [];
    }
    const firstId: number = this.detail.posts[0].id;
    const idx: number = this.detail.streamIds.indexOf(firstId);
    if (idx <= 0) {
      return [];
    }
    return this.detail.streamIds.slice(0, idx);
  }

  private laterUnloadedIds(): number[] {
    if (this.detail === null || this.detail.posts.length === 0 || this.filterMode === 'summary') {
      return [];
    }
    this.ensurePostIndex();
    const lastId: number = this.detail.posts[this.detail.posts.length - 1].id;
    const idx: number = this.detail.streamIds.indexOf(lastId);
    if (idx < 0 || idx >= this.detail.streamIds.length - 1) {
      return [];
    }
    const out: number[] = [];
    for (let i = idx + 1; i < this.detail.streamIds.length; i++) {
      if (!this.indexById.has(this.detail.streamIds[i])) {
        out.push(this.detail.streamIds[i]);
      }
    }
    return out;
  }

  // Detail updates replace the posts/stream snapshots. Build each index once
  // per snapshot so recycled rows can resolve live data without scanning the list.
  private indexedPosts: PostItem[] | null = null;
  private indexedStream: number[] | null = null;
  private indexById: Map<number, number> = new Map<number, number>();
  private byFloor: Map<number, PostItem> = new Map<number, PostItem>();
  private childrenByFloor: Map<number, PostItem[]> = new Map<number, PostItem[]>();
  private streamPositions: Map<number, number> = new Map<number, number>();

  private ensurePostIndex(): void {
    const posts: PostItem[] | null = this.detail === null ? null : this.detail.posts;
    if (posts === this.indexedPosts) {
      return;
    }
    this.indexedPosts = posts;
    this.indexById.clear();
    this.byFloor.clear();
    this.childrenByFloor.clear();
    if (posts === null) {
      return;
    }
    for (let i = 0; i < posts.length; i++) {
      const post: PostItem = posts[i];
      this.indexById.set(post.id, i);
      this.byFloor.set(post.postNumber, post);
      const parent: number = post.replyToPostNumber;
      if (parent > 0 && parent !== post.postNumber) {
        const children: PostItem[] = this.childrenByFloor.get(parent) ?? [];
        children.push(post);
        this.childrenByFloor.set(parent, children);
      }
    }
  }

  private findPostIndexById(postId: number): number {
    this.ensurePostIndex();
    return postId > 0 ? (this.indexById.get(postId) ?? -1) : -1;
  }

  /**
   * 检测相邻已加载楼层之间的未加载中间缝隙（按 postId 实时查索引，避免 ForEach 复用导致 idx 过期）。
   */
  private middleGapIdsAfterPost(postId: number): number[] {
    if (this.detail === null || this.filterMode !== 'all') {
      return [];
    }
    const postIndex: number = this.findPostIndexById(postId);
    const posts: PostItem[] = this.detail.posts;
    if (postIndex < 0 || postIndex >= posts.length - 1) {
      return [];
    }
    const curId: number = posts[postIndex].id;
    const nextId: number = posts[postIndex + 1].id;
    if (this.indexedStream !== this.detail.streamIds) {
      this.indexedStream = this.detail.streamIds;
      this.streamPositions.clear();
      for (let i = 0; i < this.detail.streamIds.length; i++) {
        this.streamPositions.set(this.detail.streamIds[i], i);
      }
    }
    const idxA: number = this.streamPositions.get(curId) ?? -1;
    const idxB: number = this.streamPositions.get(nextId) ?? -1;
    if (idxA < 0 || idxB <= idxA + 1) {
      return [];
    }
    const out: number[] = [];
    for (let i = idxA + 1; i < idxB; i++) {
      if (!this.indexById.has(this.detail.streamIds[i])) {
        out.push(this.detail.streamIds[i]);
      }
    }
    return out;
  }

  private middleGapKeyForPost(postId: number): string {
    if (this.detail === null) {
      return '';
    }
    const postIndex: number = this.findPostIndexById(postId);
    if (postIndex < 0 || postIndex >= this.detail.posts.length - 1) {
      return '';
    }
    return this.detail.posts[postIndex].id.toString() + '_' + this.detail.posts[postIndex + 1].id.toString();
  }

  private removeKeyFromList(list: string[], key: string): string[] {
    const out: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i] !== key) {
        out.push(list[i]);
      }
    }
    return out;
  }

  private pruneMissingStreamIds(streamIds: number[], requestedBatch: number[], returnedPosts: PostItem[]): number[] {
    if (requestedBatch.length === 0 || streamIds.length === 0) {
      return streamIds;
    }
    const returnedSet: Set<number> = new Set<number>();
    for (let i = 0; i < returnedPosts.length; i++) {
      returnedSet.add(returnedPosts[i].id);
    }
    const missingSet: Set<number> = new Set<number>();
    for (let i = 0; i < requestedBatch.length; i++) {
      const rid: number = requestedBatch[i];
      if (!returnedSet.has(rid)) {
        missingSet.add(rid);
      }
    }
    if (missingSet.size === 0) {
      return streamIds;
    }
    const pruned: number[] = [];
    for (let i = 0; i < streamIds.length; i++) {
      if (!missingSet.has(streamIds[i])) {
        pruned.push(streamIds[i]);
      }
    }
    return pruned;
  }

  private captureAnchorPostViewportY(anchorPostId: number): number {
    const fallbackY: number = 0;
    if (anchorPostId <= 0) {
      return fallbackY;
    }
    const idx: number = this.findPostIndexById(anchorPostId);
    if (idx < 0) {
      return fallbackY;
    }
    const listIdx: number = idx + (this.earlierUnloadedIds().length > 0 ? 2 : 1);
    try {
      const rect: RectResult = this.listScroller.getItemRect(listIdx);
      if (Number.isFinite(rect.y)) {
        return rect.y;
      }
    } catch (_err) {
      // Use the top of the clipped viewport while the item is unmeasured.
    }
    return fallbackY;
  }

  private restoreAnchorPostViewportY(topicIdSnap: number, anchorPostId: number, anchorTopY: number): void {
    if (anchorPostId <= 0) {
      return;
    }
    const settleSnap: number = ++this.scrollSettleSeq;
    this.scheduleSafeTimeout(() => {
      if (settleSnap !== this.scrollSettleSeq || this.detail === null || this.detail.id !== topicIdSnap) {
        return;
      }
      const newIdx: number = this.findPostIndexById(anchorPostId);
      if (newIdx >= 0) {
        const hasMoreEarlier: boolean = this.earlierUnloadedIds().length > 0;
        const targetListIdx: number = newIdx + (hasMoreEarlier ? 2 : 1);
        try {
          this.listScroller.scrollToIndex(
            targetListIdx,
            false,
            ScrollAlign.START,
            { extraOffset: LengthMetrics.vp(-anchorTopY) }
          );
        } catch (_err) {
          // ignore if List scroller is not yet bound
        }
      }
    }, 16);
  }

  private mergeJumpWindowDetail(existing: TopicDetail, incoming: TopicDetail): TopicDetail {
    const mergedPosts: PostItem[] = this.mergePostsInOrder(existing.posts, incoming.posts);
    const merged: TopicDetail = incoming.cloneWithPosts(mergedPosts);
    if (existing.streamIds.length > incoming.streamIds.length) {
      merged.streamIds = existing.streamIds.slice();
    }
    if (existing.hasSummary && !merged.hasSummary) {
      merged.hasSummary = true;
    }
    if (merged.bookmarkId <= 0 && existing.bookmarkId > 0 && merged.bookmarked) {
      merged.bookmarkId = existing.bookmarkId;
    }
    if (merged.relatedTopics.length === 0 && existing.relatedTopics.length > 0) {
      merged.relatedTopics = existing.relatedTopics.slice();
    }
    if (merged.recommendedTopics.length === 0 && existing.recommendedTopics.length > 0) {
      merged.recommendedTopics = existing.recommendedTopics.slice();
    }
    if (merged.suggestedTopics.length === 0 && existing.suggestedTopics.length > 0) {
      merged.suggestedTopics = existing.suggestedTopics.slice();
    }
    return merged;
  }

  private async loadMiddleGapAfterPost(postId: number, fromBelow: boolean = false): Promise<void> {
    if (this.detail === null) {
      return;
    }
    const gapIds: number[] = this.middleGapIdsAfterPost(postId);
    const key: string = this.middleGapKeyForPost(postId);
    if (gapIds.length === 0 || key.length === 0 || this.loadingGapKeys.includes(key)) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const postIdx: number = this.findPostIndexById(postId);
    const postListIdx: number = postIdx >= 0 ? (postIdx + (this.earlierUnloadedIds().length > 0 ? 2 : 1)) : -1;
    const effectiveFromBelow: boolean = fromBelow || (postListIdx >= 0 && this.firstVisibleIdx > postListIdx);
    let anchorPostId: number = 0;
    let anchorTopY: number = 0;
    if (effectiveFromBelow && postIdx >= 0 && postIdx + 1 < this.detail.posts.length) {
      anchorPostId = this.detail.posts[postIdx + 1].id;
      anchorTopY = this.captureAnchorPostViewportY(anchorPostId);
    }
    this.loadingGapKeys = this.loadingGapKeys.concat([key]);
    this.failedGapKeys = this.removeKeyFromList(this.failedGapKeys, key);
    const batch: number[] = effectiveFromBelow
      ? gapIds.slice(Math.max(0, gapIds.length - 20))
      : gapIds.slice(0, 20);
    const res: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, batch);
    if (this.disposed) {
      return;
    }
    this.loadingGapKeys = this.removeKeyFromList(this.loadingGapKeys, key);
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const nextStream: number[] = this.pruneMissingStreamIds(this.detail.streamIds, batch, res.data);
      const merged: PostItem[] = res.data.length > 0
        ? this.mergePostsInOrder(this.detail.posts, res.data)
        : this.detail.posts;
      const updated: TopicDetail = this.detail.cloneWithPosts(merged);
      updated.streamIds = nextStream;
      this.emitDetailMutation(updated);
      if (effectiveFromBelow && anchorPostId > 0 && res.data.length > 0) {
        this.restoreAnchorPostViewportY(topicIdSnap, anchorPostId, anchorTopY);
      }
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      if (!this.failedGapKeys.includes(key)) {
        this.failedGapKeys = this.failedGapKeys.concat([key]);
      }
    }
  }

  private async loadEarlierBatch(): Promise<void> {
    if (this.disposed || this.detail === null || this.loadingEarlier) {
      this.clearPullRefreshState();
      return;
    }
    const earlier: number[] = this.earlierUnloadedIds();
    if (earlier.length === 0) {
      this.clearPullRefreshState();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const anchorPostIdx: number = Math.max(0, Math.min(this.detail.posts.length - 1, this.firstVisibleIdx - 2));
    const anchorPostId: number = this.detail.posts.length > 0 ? this.detail.posts[anchorPostIdx].id : 0;
    const anchorTopY: number = this.captureAnchorPostViewportY(anchorPostId);
    this.loadingEarlier = true;
    this.earlierError = '';
    this.earlierNeedsVerify = false;
    const batch: number[] = earlier.slice(Math.max(0, earlier.length - 20));
    const res: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, batch);
    if (this.disposed) {
      return;
    }
    this.loadingEarlier = false;
    this.clearPullRefreshState();
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const nextStream: number[] = this.pruneMissingStreamIds(this.detail.streamIds, batch, res.data);
      if (res.data.length > 0) {
        this.armSuppressAutoLoadEarlier(1000);
        const merged: PostItem[] = this.mergePostsInOrder(this.detail.posts, res.data);
        const updated: TopicDetail = this.detail.cloneWithPosts(merged);
        updated.streamIds = nextStream;
        this.emitDetailMutation(updated);
        this.restoreAnchorPostViewportY(topicIdSnap, anchorPostId, anchorTopY);
      } else if (nextStream.length !== this.detail.streamIds.length) {
        // 请求批次内的楼层均已删除/隐藏，剔除幽灵 ID 防止无限触发顶部加载
        const updated: TopicDetail = this.detail.cloneWithPosts(this.detail.posts);
        updated.streamIds = nextStream;
        this.emitDetailMutation(updated);
      }
    } else if (res.challengeRequired) {
      this.earlierNeedsVerify = true;
    } else if (!res.ok) {
      this.earlierError = res.errorMessage.length > 0 ? res.errorMessage : '加载前文回复失败';
    }
  }

  private async loadLaterBatch(): Promise<void> {
    if (this.disposed || this.detail === null || this.loadingLater) {
      return;
    }
    const later: number[] = this.laterUnloadedIds();
    if (later.length === 0) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    this.loadingLater = true;
    this.laterError = '';
    this.laterNeedsVerify = false;
    const batch: number[] = later.slice(0, 20);
    const res: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, batch);
    if (this.disposed) {
      return;
    }
    this.loadingLater = false;
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const nextStream: number[] = this.pruneMissingStreamIds(this.detail.streamIds, batch, res.data);
      const merged: PostItem[] = res.data.length > 0
        ? this.mergePostsInOrder(this.detail.posts, res.data)
        : this.detail.posts;
      if (res.data.length > 0 || nextStream.length !== this.detail.streamIds.length) {
        const updated: TopicDetail = this.detail.cloneWithPosts(merged);
        updated.streamIds = nextStream;
        this.emitDetailMutation(updated);
      }
    } else if (res.challengeRequired) {
      this.laterNeedsVerify = true;
    } else if (!res.ok) {
      this.laterError = res.errorMessage.length > 0 ? res.errorMessage : '加载后续楼层失败';
    }
  }

  private mergePostsInOrder(existing: PostItem[], incoming: PostItem[]): PostItem[] {
    const byId: Map<number, PostItem> = new Map<number, PostItem>();
    for (let i = 0; i < existing.length; i++) {
      byId.set(existing[i].id, existing[i]);
    }
    for (let i = 0; i < incoming.length; i++) {
      const inc: PostItem = incoming[i];
      const prev: PostItem | undefined = byId.get(inc.id);
      if (prev !== undefined && inc.authorBadges.length === 0 && prev.authorBadges.length > 0) {
        const enriched: PostItem = inc.cloneUpdated();
        enriched.authorBadges = prev.authorBadges.slice();
        byId.set(inc.id, enriched);
      } else {
        byId.set(inc.id, inc);
      }
    }
    const merged: PostItem[] = [];
    byId.forEach((p: PostItem) => {
      merged.push(p);
    });
    merged.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);
    return merged;
  }

  private findLoadedPostByNumber(postNumber: number): PostItem | null {
    this.ensurePostIndex();
    return postNumber > 0 ? (this.byFloor.get(postNumber) ?? null) : null;
  }

  private findLocalChildReplies(parentPostNumber: number): PostItem[] {
    this.ensurePostIndex();
    return this.childrenByFloor.get(parentPostNumber) ?? TopicDetailView.EMPTY_CHILD_REPLIES;
  }

  private resolveLivePostById(postId: number, fallback: PostItem): PostItem {
    const index: number = this.findPostIndexById(postId);
    return index >= 0 && this.detail !== null ? this.detail.posts[index] : fallback;
  }

  private async jumpToFloor(
    targetFloor: number,
    returnFromFloor: number = 0,
    alignTail: boolean = false,
    focusFooter: boolean = false
  ): Promise<void> {
    if (this.detail === null) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    this.armSuppressAutoLoadEarlier(focusFooter ? 1400 : 1000);
    const lastLoadedFloor: number = this.detail.posts.length > 0
      ? this.detail.posts[this.detail.posts.length - 1].postNumber
      : 1;
    const maxKnownFloor: number = Math.max(this.totalFloorCount(), lastLoadedFloor);
    const clamped: number = targetFloor >= 999999
      ? maxKnownFloor
      : Math.max(1, targetFloor);
    if (clamped === 1) {
      this.userScrolledTopic = true;
      this.recordCurrentReadingFloor(1, true, true);
    }
    if (returnFromFloor > 0 && returnFromFloor !== clamped) {
      this.returnFloorNumber = returnFromFloor;
    }
    // 已加载楼层直接精准定位并高亮
    if (this.scrollToLoadedFloor(clamped, alignTail, !alignTail && !focusFooter, focusFooter)) {
      this.scheduleHighlightAutoClear(clamped);
      return;
    }
    const reqSeq: number = ++this.jumpReqSeq;
    this.fetchingJumpWindow = true;
    // 无损窗口加载：保留已加载楼层，中间缝隙由 middleGap 自动呈现；
    // 末楼跳转 (`alignTail`) 需确保 streamIds 完整，避免流截断时跳到伪末尾。
    const canFastStreamJump: boolean = this.filterMode === 'all' &&
      this.detail.streamIds.length >= clamped &&
      (!alignTail || this.detail.streamIds.length >= this.detail.postsCount);
    if (canFastStreamJump) {
      const targetStreamIdx: number = alignTail
        ? Math.max(0, this.detail.streamIds.length - 1)
        : (clamped - 1);
      const winStart: number = alignTail
        ? Math.max(0, this.detail.streamIds.length - 20)
        : Math.max(0, targetStreamIdx - 5);
      const winEnd: number = Math.min(this.detail.streamIds.length, winStart + 20);
      const loadedIds: Set<number> = new Set<number>(this.detail.posts.map((p: PostItem) => p.id));
      const fetchIds: number[] = [];
      for (let idx = winStart; idx < winEnd; idx++) {
        const sid: number = this.detail.streamIds[idx];
        if (!loadedIds.has(sid)) {
          fetchIds.push(sid);
        }
      }
      if (fetchIds.length > 0) {
        const postsRes: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, fetchIds);
        if (this.disposed || reqSeq !== this.jumpReqSeq || this.detail === null || this.detail.id !== topicIdSnap) {
          if (!this.disposed) {
            this.fetchingJumpWindow = false;
          }
          return;
        }
        if (postsRes.ok && postsRes.data !== null && postsRes.data.length > 0) {
          const merged: PostItem[] = this.mergePostsInOrder(this.detail.posts, postsRes.data);
          const updated: TopicDetail = this.detail.cloneWithPosts(merged);
          this.cachedAllDetail = updated;
          let containsExactTarget: boolean = false;
          for (let i = 0; i < merged.length; i++) {
            if (merged[i].postNumber === clamped) {
              containsExactTarget = true;
              break;
            }
          }
          if (containsExactTarget || alignTail) {
            this.fetchingJumpWindow = false;
            this.onDetailUpdated(updated, false);
            this.scheduleHighlightAutoClear(clamped);
            this.scheduleSafeTimeout(() => {
              if (this.detail !== null && this.detail.id === topicIdSnap) {
                this.scrollToLoadedFloor(clamped, alignTail, false, focusFooter, true);
              }
            }, 48);
            return;
          }
          // 存在前置删帖导致 streamIds 偏位，同步已合并内容并回落服务端按楼号拉取
          this.onDetailUpdated(updated, false);
        }
      }
    }
    // 兜底按楼号请求服务端窗口
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(topicIdSnap, clamped);
    if (this.disposed) {
      return;
    }
    this.fetchingJumpWindow = false;
    if (reqSeq !== this.jumpReqSeq || this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const mergedDetail: TopicDetail = this.filterMode === 'all'
        ? this.mergeJumpWindowDetail(this.detail, res.data)
        : res.data;
      this.filterMode = 'all';
      this.cachedAllDetail = mergedDetail;
      this.onDetailUpdated(mergedDetail, false);
      this.scheduleHighlightAutoClear(clamped);
      this.scheduleSafeTimeout(() => {
        if (this.detail !== null && this.detail.id === topicIdSnap) {
          this.scrollToLoadedFloor(clamped, alignTail, false, focusFooter, true);
        }
      }, 48);
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast('跳转楼层失败');
    }
  }

  /**
   * 无缝筛选切换（1:1 对齐 Android `TopicFilterTransition`）：
   * - 切回 `all` 时优先 0ms 瞬时恢复 `cachedAllDetail`；
   * - 切换期间保留 1 楼对象与 `authorBadges`、`hasSummary` 不闪烁不丢失。
   */
  private async switchFilterMode(mode: 'all' | 'summary' | 'only_op' | 'only_me'): Promise<void> {
    if (this.detail === null || this.filterMode === mode) {
      return;
    }
    const viewerUsername: string = this.currentUsername.trim();
    if (mode === 'only_me' && (!this.isLoggedIn || viewerUsername.length === 0)) {
      this.onRequireLogin();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const prevHasSummary: boolean = this.detail.hasSummary;
    const prevOpPost: PostItem | null = this.detail.posts.length > 0 && this.detail.posts[0].postNumber === 1
      ? this.detail.posts[0]
      : null;

    if (this.filterMode === 'all') {
      this.cachedAllDetail = this.detail;
    }
    if (mode === 'all' && this.cachedAllDetail !== null && this.cachedAllDetail.id === topicIdSnap) {
      this.filterMode = 'all';
      this.filterSwitching = false;
      this.onDetailUpdated(this.cachedAllDetail);
      this.emitOpenTopicStateNow();
      return;
    }

    const reqSeq: number = ++this.filterReqSeq;
    this.filterSwitching = true;
    const filterUser: string = mode === 'only_op'
      ? this.detail.opUsername
      : (mode === 'only_me' ? viewerUsername : '');
    const summary: boolean = mode === 'summary';
    const res: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(topicIdSnap, 0, filterUser, summary);
    if (this.disposed || reqSeq !== this.filterReqSeq || this.detail === null || this.detail.id !== topicIdSnap) {
      if (!this.disposed) {
        this.filterSwitching = false;
      }
      return;
    }
    this.filterSwitching = false;
    if (res.ok && res.data !== null) {
      const incoming: TopicDetail = res.data;
      if (prevHasSummary && !incoming.hasSummary) {
        incoming.hasSummary = true;
      }
      if (prevOpPost !== null && incoming.posts.length > 0 && incoming.posts[0].postNumber === 1) {
        const mergedPosts: PostItem[] = incoming.posts.slice();
        if (mergedPosts[0].authorBadges.length === 0 && prevOpPost.authorBadges.length > 0) {
          const enrichedOp: PostItem = mergedPosts[0].cloneUpdated();
          enrichedOp.authorBadges = prevOpPost.authorBadges.slice();
          mergedPosts[0] = enrichedOp;
        }
        const finalDetail: TopicDetail = incoming.cloneWithPosts(mergedPosts);
        this.filterMode = mode;
        if (mode === 'all') {
          this.cachedAllDetail = finalDetail;
        } else {
          this.expectingFilterPropEcho = true;
        }
        this.onDetailUpdated(finalDetail, mode !== 'all');
        this.emitOpenTopicStateNow();
      } else {
        this.filterMode = mode;
        if (mode === 'all') {
          this.cachedAllDetail = incoming;
        } else {
          this.expectingFilterPropEcho = true;
        }
        this.onDetailUpdated(incoming, mode !== 'all');
        this.emitOpenTopicStateNow();
      }
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private async toggleTopicBookmark(): Promise<void> {
    if (this.detail === null) {
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    let firstPostId: number = 0;
    for (let i = 0; i < this.detail.posts.length; i++) {
      if (this.detail.posts[i].postNumber === 1 && this.detail.posts[i].id > 0) {
        firstPostId = this.detail.posts[i].id;
        break;
      }
    }
    if (firstPostId <= 0 && this.detail.streamIds.length > 0) {
      firstPostId = this.detail.streamIds[0];
    }
    const existingBmId: number = this.detail.bookmarkId > 0
      ? this.detail.bookmarkId
      : DiscourseClient.getCachedTopicBookmarkId(topicIdSnap);
    const res: ApiResult<boolean> = await DiscourseClient.toggleTopicBookmark(
      topicIdSnap,
      this.detail.bookmarked,
      firstPostId,
      existingBmId
    );
    if (this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const bookmarkedVal: boolean = res.data;
      const nextBmId: number = bookmarkedVal ? DiscourseClient.getCachedTopicBookmarkId(topicIdSnap) : 0;
      const syncPosts = (posts: PostItem[]): PostItem[] => {
        if (firstPostId <= 0) {
          return posts;
        }
        let changed: boolean = false;
        const out: PostItem[] = posts.map((p: PostItem) => {
          if (p.id === firstPostId) {
            changed = true;
            const c: PostItem = p.cloneUpdated();
            c.bookmarked = bookmarkedVal;
            c.bookmarkId = nextBmId;
            if (!bookmarkedVal) {
              c.bookmarkName = '';
              c.bookmarkReminderAtIso = '';
            }
            return c;
          }
          return p;
        });
        return changed ? out : posts;
      };
      const updated: TopicDetail = this.detail.cloneWithPosts(syncPosts(this.detail.posts));
      updated.bookmarked = bookmarkedVal;
      updated.bookmarkId = nextBmId;
      if (!bookmarkedVal) {
        updated.bookmarkName = '';
        updated.bookmarkReminderAtIso = '';
      }
      this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => {
        const nextAll: TopicDetail = all.cloneWithPosts(syncPosts(all.posts));
        nextAll.bookmarked = bookmarkedVal;
        nextAll.bookmarkId = nextBmId;
        if (!bookmarkedVal) {
          nextAll.bookmarkName = '';
          nextAll.bookmarkReminderAtIso = '';
        }
        return nextAll;
      });
      this.onToast(bookmarkedVal ? '已收藏话题' : '已移除话题收藏');
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private isPrivateMessage(): boolean {
    return this.detail !== null && this.detail.archetype === 'private_message';
  }

  private knownBookmarkNamesForEditor(): string[] {
    const out: string[] = [];
    if (this.detail === null) {
      return out;
    }
    if (this.detail.bookmarkName.trim().length > 0) {
      out.push(this.detail.bookmarkName.trim());
    }
    for (let i = 0; i < this.detail.posts.length; i++) {
      const nm: string = this.detail.posts[i].bookmarkName.trim();
      if (nm.length > 0) {
        out.push(nm);
      }
    }
    return out;
  }

  private jumpToTopFloor(): void {
    this.dismissResumedBanner();
    const visiblePosts: PostItem[] = this.filteredDisplayPosts();
    let hasOpInVisible: boolean = false;
    for (let i = 0; i < visiblePosts.length; i++) {
      if (visiblePosts[i].postNumber === 1) {
        hasOpInVisible = true;
        break;
      }
    }
    if (hasOpInVisible) {
      try {
        this.listScroller.scrollToIndex(0, this.enableAnimations, ScrollAlign.START);
      } catch (_err) {
        this.jumpToFloor(1, 0, false, false);
      }
    } else {
      this.jumpToFloor(1, 0, false, false);
    }
  }

  private isPmArchived(): boolean {
    return this.pmArchivedLocal || (this.detail !== null && this.detail.archived);
  }

  private closePmMembers(): void {
    this.pmMemberEpoch += 1;
    this.showPmMembers = false;
    this.pmMemberBusy = false;
    this.pmInviteName = '';
    this.pmConfirmRemove = '';
    this.pmMemberError = '';
  }

  private async updatePmMember(username: string, remove: boolean): Promise<void> {
    const name = username.trim().replace(/^@/, '');
    if (!this.detail || !this.isPrivateMessage() || !this.isLoggedIn || this.pmMemberBusy ||
      (remove ? !this.detail.canRemoveAllowedUsers : !this.detail.canInviteTo)) {
      return;
    }
    const key = name.toLowerCase();
    if (name.length === 0 || key === this.currentUsername.toLowerCase() || /[\s,@]/.test(name)) {
      this.pmMemberError = '请填写其他成员的用户名';
      return;
    }
    const exists = this.detail.allowedUsers.some((member: string) => member.toLowerCase() === key);
    if (remove !== exists) {
      this.pmMemberError = remove ? '该成员已不在私信中' : '该用户已是成员';
      return;
    }
    this.pmMemberError = '';
    if (remove && this.pmConfirmRemove !== name) {
      this.pmConfirmRemove = name;
      return;
    }
    const topicId = this.detail.id;
    const gen = ArkWebApiBridge.shared().getSessionGen();
    const epoch = ++this.pmMemberEpoch;
    this.pmMemberBusy = true;
    try {
      const result = await DiscourseClient.changePmMember(topicId, name, remove);
      if (this.disposed || !this.detail || this.detail.id !== topicId || gen !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      if (result.ok) {
        if (epoch === this.pmMemberEpoch) {
          this.closePmMembers();
        }
        this.onToast(remove ? '已移除 @' + name : '已邀请 @' + name);
        this.refreshTopicInPlace(false);
      } else if (epoch === this.pmMemberEpoch) {
        if (result.challengeRequired) {
          this.closePmMembers();
          this.onTriggerVerify();
        } else {
          this.pmMemberError = result.errorMessage;
        }
      }
    } catch (_) {
      if (epoch === this.pmMemberEpoch) {
        this.pmMemberError = '成员变更未确认，请刷新后核对';
      }
    } finally {
      if (epoch === this.pmMemberEpoch) {
        this.pmMemberBusy = false;
        this.pmConfirmRemove = '';
      }
    }
  }

  @Builder
  private pmMembersDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column().width('100%').height('100%').backgroundColor('#73000000').onClick(() => this.closePmMembers())
      if (this.detail !== null) {
        Column({ space: 12 }) {
          Row() {
            Text('私信成员').fontWeight(FontWeight.Bold).fontSize(17).fontColor(this.palette.inkPrimary)
            Blank()
            Button('关闭').fontSize(14).type(ButtonType.Capsule).onClick(() => this.closePmMembers())
          }.width('100%')
          Scroll() {
            Column() {
              ForEach(this.detail.allowedUsers, (name: string) => {
                Row({ space: 8 }) {
                  Text('@' + name).fontSize(15).fontColor(this.palette.inkPrimary).layoutWeight(1)
                  if (this.detail !== null && this.detail.canRemoveAllowedUsers &&
                    name.toLowerCase() !== this.currentUsername.toLowerCase()) {
                    Button(this.pmConfirmRemove === name ? '确认移除' : '移除')
                      .fontSize(14).fontColor(this.palette.dangerText).backgroundColor(this.palette.subtleSurface)
                      .enabled(!this.pmMemberBusy).onClick(() => this.updatePmMember(name, true))
                  }
                }.width('100%').constraintSize({ minHeight: 46 })
              }, (name: string) => name)
            }.width('100%')
          }.width('100%').constraintSize({ maxHeight: '48%' })
          if (this.detail.canInviteTo) {
            Row({ space: 8 }) {
              TextInput({ text: this.pmInviteName, placeholder: '成员用户名' })
                .layoutWeight(1).enabled(!this.pmMemberBusy)
                .onChange((value: string) => {
                  this.pmInviteName = value;
                  this.pmConfirmRemove = '';
                })
                .onSubmit(() => this.updatePmMember(this.pmInviteName, false))
              Button('邀请').enabled(!this.pmMemberBusy && this.pmInviteName.trim().length > 0)
                .onClick(() => this.updatePmMember(this.pmInviteName, false))
            }.width('100%')
          }
          if (this.pmMemberError.length > 0) {
            Text(this.pmMemberError).fontSize(13).fontColor(this.palette.dangerText).width('100%')
          }
        }.width('90%').constraintSize({ maxWidth: 440 }).padding(16).borderRadius(16)
        .backgroundColor(this.palette.cardSurface)
      }
    }.width('100%').height('100%')
  }

  private async togglePrivateMessageArchive(): Promise<void> {
    if (this.detail === null || this.pmArchiveBusy) {
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const nextArchive: boolean = !this.isPmArchived();
    this.pmArchiveBusy = true;
    const res: ApiResult<boolean> = await DiscourseClient.archivePrivateMessage(topicIdSnap, nextArchive);
    if (this.disposed) {
      return;
    }
    this.pmArchiveBusy = false;
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok) {
      this.pmArchivedLocal = nextArchive;
      const updated: TopicDetail = this.detail.cloneWithPosts(this.detail.posts);
      updated.archived = nextArchive;
      this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => {
        const nextAll: TopicDetail = all.cloneWithPosts(all.posts);
        nextAll.archived = nextArchive;
        return nextAll;
      });
      this.onToast(nextArchive ? '已归档私信' : '已移回收件箱');
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '私信操作失败');
    }
  }

  private mutateReactionsArray(
    existing: PostReactionChip[],
    prevReactionId: string,
    targetReactionId: string,
    nextActive: boolean
  ): PostReactionChip[] {
    const out: PostReactionChip[] = [];
    for (let i = 0; i < existing.length; i++) {
      out.push(new PostReactionChip(existing[i].id, existing[i].count));
    }
    if (prevReactionId.length > 0 && (!nextActive || prevReactionId !== targetReactionId)) {
      for (let i = 0; i < out.length; i++) {
        if (out[i].id === prevReactionId) {
          out[i].count = Math.max(0, out[i].count - 1);
          break;
        }
      }
    }
    if (nextActive) {
      let found: boolean = false;
      for (let i = 0; i < out.length; i++) {
        if (out[i].id === targetReactionId) {
          out[i].count += 1;
          found = true;
          break;
        }
      }
      if (!found) {
        out.push(new PostReactionChip(targetReactionId, 1));
      }
    }
    const cleaned: PostReactionChip[] = [];
    for (let i = 0; i < out.length; i++) {
      if (out[i].count > 0) {
        cleaned.push(out[i]);
      }
    }
    return cleaned;
  }

  private async handleTogglePostLike(post: PostItem, reactionId: string): Promise<void> {
    if (this.detail === null) {
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const prevReactionId: string = post.myReactionId.length > 0
      ? post.myReactionId
      : (post.likedByMe ? 'heart' : '');
    const currentlyActive: boolean = prevReactionId === reactionId;
    const res: ApiResult<boolean> | null = await DiscourseClient.toggleReaction(post.id, reactionId, currentlyActive);
    if (res === null || this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const nextActive: boolean = res.data;
      if (nextActive === currentlyActive) {
        return;
      }
      const applyLikeToPosts = (srcPosts: PostItem[]): PostItem[] => {
        const out: PostItem[] = [];
        for (let i = 0; i < srcPosts.length; i++) {
          const cur: PostItem = srcPosts[i];
          if (cur.id === post.id) {
            const cloned: PostItem = cur.cloneUpdated();
            const baseReactions: PostReactionChip[] = cloned.reactions.length > 0
              ? cloned.reactions
              : (cloned.likeCount > 0 ? [new PostReactionChip('heart', cloned.likeCount)] : []);
            cloned.reactions = this.mutateReactionsArray(baseReactions, prevReactionId, reactionId, nextActive);
            cloned.myReactionId = nextActive ? reactionId : '';
            cloned.likedByMe = nextActive && reactionId === 'heart';
            if (nextActive && prevReactionId.length === 0) {
              cloned.likeCount = cloned.likeCount + 1;
            } else if (!nextActive && prevReactionId.length > 0) {
              cloned.likeCount = Math.max(0, cloned.likeCount - 1);
            }
            out.push(cloned);
          } else {
            out.push(cur);
          }
        }
        return out;
      };
      const updated: TopicDetail = this.detail.cloneWithPosts(applyLikeToPosts(this.detail.posts));
      this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => all.cloneWithPosts(applyLikeToPosts(all.posts)));
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private async handleToggleAcceptAnswer(post: PostItem): Promise<void> {
    if (this.detail === null) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const nextAccept: boolean = !post.isAcceptedAnswer;
    const res: ApiResult<boolean> = await DiscourseClient.toggleAcceptAnswer(post.id, nextAccept);
    if (this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null) {
      const applyAcceptToDetail = (src: TopicDetail): TopicDetail => {
        const nextPosts: PostItem[] = [];
        for (let i = 0; i < src.posts.length; i++) {
          const cur: PostItem = src.posts[i].cloneUpdated();
          if (cur.id === post.id) {
            cur.isAcceptedAnswer = nextAccept;
          } else if (nextAccept) {
            cur.isAcceptedAnswer = false;
          }
          nextPosts.push(cur);
        }
        const nextDetail: TopicDetail = src.cloneWithPosts(nextPosts);
        nextDetail.acceptedAnswerPostNumber = nextAccept ? post.postNumber : 0;
        nextDetail.hasAcceptedAnswer = nextAccept;
        return nextDetail;
      };
      const updated: TopicDetail = applyAcceptToDetail(this.detail);
      this.emitDetailMutation(updated, applyAcceptToDetail);
      this.onToast(nextAccept ? '已采纳为最佳解答' : '已取消采纳');
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private async handleBoostMutation(postId: number, deletedBoostId: number): Promise<void> {
    if (this.disposed || this.detail === null) {
      return;
    }
    if (deletedBoostId > 0) {
      const removeBoostFromPosts = (srcPosts: PostItem[]): PostItem[] => {
        const out: PostItem[] = [];
        for (let i = 0; i < srcPosts.length; i++) {
          const cur: PostItem = srcPosts[i].cloneUpdated();
          if (cur.id === postId) {
            cur.boosts = cur.boosts.filter((b) => b.id !== deletedBoostId);
          }
          out.push(cur);
        }
        return out;
      };
      const updated: TopicDetail = this.detail.cloneWithPosts(removeBoostFromPosts(this.detail.posts));
      this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => all.cloneWithPosts(removeBoostFromPosts(all.posts)));
      return;
    }
    const topicIdSnap: number = this.detail.id;
    const res: ApiResult<PostItem[]> = await DiscourseClient.fetchTopicPostsByIds(topicIdSnap, [postId]);
    if (!this.disposed && res.ok && res.data !== null && res.data.length > 0 && this.detail !== null && this.detail.id === topicIdSnap) {
      const updatedPost: PostItem = res.data[0];
      const replacePost = (srcPosts: PostItem[]): PostItem[] => {
        const out: PostItem[] = [];
        for (let i = 0; i < srcPosts.length; i++) {
          const cur: PostItem = srcPosts[i];
          out.push(cur.id === postId ? updatedPost : cur);
        }
        return out;
      };
      const updated: TopicDetail = this.detail.cloneWithPosts(replacePost(this.detail.posts));
      this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => all.cloneWithPosts(replacePost(all.posts)));
    }
  }

  private handlePostPollsUpdated(postId: number, nextPolls: PollModel[]): void {
    if (this.disposed || this.detail === null) {
      return;
    }
    const applyPolls = (srcPosts: PostItem[]): PostItem[] => {
      const out: PostItem[] = [];
      for (let i = 0; i < srcPosts.length; i++) {
        const cur: PostItem = srcPosts[i];
        if (cur.id === postId) {
          const cloned: PostItem = cur.cloneUpdated();
          cloned.polls = nextPolls.slice();
          out.push(cloned);
        } else {
          out.push(cur);
        }
      }
      return out;
    };
    const updated: TopicDetail = this.detail.cloneWithPosts(applyPolls(this.detail.posts));
    this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => all.cloneWithPosts(applyPolls(all.posts)));
  }

  private topicTocHeadings(): TocHeadingEntry[] {
    if (this.detail === null || this.detail.posts.length === 0) {
      return [];
    }
    return extractMultiPostTocHeadings(this.detail.posts);
  }

  private hasTopicToc(): boolean {
    return this.topicTocHeadings().length >= 3;
  }

  private suggestedCategoryLabel(st: TopicSummary): string {
    if (st.categoryName.trim().length > 0) {
      return st.categoryName;
    }
    const matched: CategoryMeta | undefined = DiscourseClient.getCategoryById(st.categoryId);
    if (matched !== undefined && matched.name.trim().length > 0) {
      return matched.name;
    }
    return '分类 #' + st.categoryId.toString();
  }

  private measureReaderActions(size: SizeOptions): void {
    const w: number = Number(size.width);
    this.onActionsWidthChange(w > 0 ? w : 0);
    const h: number = Number(size.height);
    if (h > 0 && Math.abs(h - this.measuredReaderActionsHeightVp) > 0.5) {
      this.measuredReaderActionsHeightVp = h;
    }
  }

  private async confirmDeletePost(): Promise<void> {
    const target: PostItem | null = this.pendingDeletePost;
    if (target === null || this.detail === null || this.deletePostBusy) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    this.deletePostBusy = true;
    const res: ApiResult<boolean> = await DiscourseClient.deletePost(target.id);
    if (this.disposed) {
      return;
    }
    this.deletePostBusy = false;
    this.pendingDeletePost = null;
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok) {
      const applyDelete = (src: TopicDetail): TopicDetail => {
        const next: PostItem[] = [];
        for (let i = 0; i < src.posts.length; i++) {
          if (src.posts[i].id !== target.id) {
            next.push(src.posts[i]);
          }
        }
        const nextDetail: TopicDetail = src.cloneWithPosts(next);
        nextDetail.streamIds = nextDetail.streamIds.filter((sid: number) => sid !== target.id);
        nextDetail.postsCount = Math.max(1, nextDetail.postsCount - 1);
        return nextDetail;
      };
      const updated: TopicDetail = applyDelete(this.detail);
      this.emitDetailMutation(updated, applyDelete);
      this.onToast('回复已删除');
    } else if (res.challengeRequired) {
      this.onTriggerVerify();
    } else {
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : '删除失败，请稍后重试');
    }
  }

  /**
   * 增强本地摘要：首楼核心内容 + 点赞最高的前 3 条高价值回复（当站内 Discourse AI 总结不可用时回退）。
   */
  private summarizeLocallySmart(): string {
    if (this.detail === null || this.detail.posts.length === 0) {
      return '暂无可用的话题内容生成摘要。';
    }
    const lines: string[] = [];
    const opSnippet: string = postPreviewText(this.detail.posts[0].cookedHtml, 160);
    if (opSnippet.length > 0) {
      lines.push('主贴要点：' + opSnippet);
    }
    const candidates: PostItem[] = [];
    for (let i = 1; i < this.detail.posts.length; i++) {
      const p: PostItem = this.detail.posts[i];
      if (p.postType === 1 && p.deletedAtIso.length === 0) {
        candidates.push(p);
      }
    }
    candidates.sort((a: PostItem, b: PostItem) => b.likeCount - a.likeCount);
    const topReplies: PostItem[] = candidates.slice(0, 3);
    for (let i = 0; i < topReplies.length; i++) {
      const r: PostItem = topReplies[i];
      const snippet: string = postPreviewText(r.cookedHtml, 90);
      if (snippet.length > 0) {
        lines.push('• #' + r.postNumber.toString() + ' @' + r.username + '：' + snippet);
      }
    }
    return lines.length > 0 ? lines.join('\n') : '首楼暂无纯文本内容。';
  }

  private async toggleAiSummary(): Promise<void> {
    if (this.detail === null) {
      return;
    }
    this.aiSummaryVisible = !this.aiSummaryVisible;
    if (!this.aiSummaryVisible || this.aiSummaryText.length > 0 || this.aiSummaryLoading) {
      return;
    }
    const topicIdSnap: number = this.detail.id;
    this.aiSummaryLoading = true;
    const res: ApiResult<string> = await DiscourseClient.fetchTopicAiSummary(topicIdSnap);
    if (this.disposed) {
      return;
    }
    this.aiSummaryLoading = false;
    if (this.detail === null || this.detail.id !== topicIdSnap) {
      return;
    }
    if (res.ok && res.data !== null && res.data.trim().length > 0) {
      this.aiSummaryRemote = true;
      this.aiSummaryText = res.data.trim();
    } else {
      this.aiSummaryRemote = false;
      this.aiSummaryText = this.summarizeLocallySmart();
    }
  }

  private filteredDisplayPosts(): PostItem[] {
    if (this.detail === null) {
      return [];
    }
    return this.detail.posts;
  }

  private searchMatchIndices(): number[] {
    if (this.detail === null) {
      return [];
    }
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw.length === 0) {
      return [];
    }
    const indices: number[] = [];
    for (let i = 0; i < this.detail.posts.length; i++) {
      const p: PostItem = this.detail.posts[i];
      const hay: string = (p.username + ' ' + p.displayName + ' ' + p.cookedHtml.replace(/<[^>]+>/g, ' ')).toLowerCase();
      if (hay.includes(kw)) {
        indices.push(i);
      }
    }
    return indices;
  }

  private searchMatchCounterLabel(): string {
    const matches: number[] = this.searchMatchIndices();
    if (matches.length === 0) {
      return '0/0';
    }
    const safeIdx: number = ((this.searchMatchCursor % matches.length) + matches.length) % matches.length;
    return (safeIdx + 1).toString() + '/' + matches.length.toString();
  }

  private jumpSearchMatch(step: number): void {
    if (this.detail === null) {
      return;
    }
    const matches: number[] = this.searchMatchIndices();
    if (matches.length === 0) {
      this.localHighlightFloor = 0;
      return;
    }
    const nextCursor: number = step === 0 ? 0 : (((this.searchMatchCursor + step) % matches.length) + matches.length) % matches.length;
    this.searchMatchCursor = nextCursor;
    const postIdx: number = matches[nextCursor];
    const targetPnum: number = this.detail.posts[postIdx].postNumber;
    this.localHighlightFloor = targetPnum;
    this.scrollToLoadedFloor(targetPnum, false, true);
  }

  private displayTopicTitle(): string {
    if (this.detail === null) {
      return '';
    }
    return LinuxDoEmojiCatalog.replaceShortcodesInText(this.detail.title);
  }

  private copyTopicLink(): void {
    if (this.detail === null) {
      return;
    }
    const link: string = 'https://linux.do/t/topic/' + this.detail.id.toString();
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, link);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (this.disposed) {
          return;
        }
        this.copiedLink = true;
        this.onToast('已复制链接');
        this.scheduleSafeTimeout(() => {
          this.copiedLink = false;
        }, 2000);
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private syncDisplayReadingFloor(): void {
    const nextFloor: number = this.currentReadingFloor();
    if (nextFloor !== this.displayReadingFloor) {
      this.displayReadingFloor = nextFloor;
    }
    const pastHeader: boolean = this.firstVisibleIdx > 0;
    if (pastHeader !== this.scrolledPastHeader) {
      this.scrolledPastHeader = pastHeader;
    }
  }

  private isShowTitleInBar(): boolean {
    return this.detail !== null && this.scrolledPastHeader;
  }

  private hasDualFooterTopicTabs(): boolean {
    return this.detail !== null &&
      this.detail.relatedTopics.length > 0 &&
      this.detail.recommendedTopics.length > 0;
  }

  private singleFooterHeadingLabel(): string {
    if (this.detail !== null &&
      this.detail.relatedTopics.length === 0 &&
      this.detail.recommendedTopics.length > 0) {
      return '推荐话题';
    }
    return '相关推荐话题';
  }

  private suggestedTopicsList(): TopicSummary[] {
    if (
      this.detail === null ||
      this.filterMode === 'only_op' ||
      this.filterMode === 'only_me' ||
      this.detail.archetype === 'private_message'
    ) {
      return [];
    }
    if (this.detail.relatedTopics.length > 0 && this.detail.recommendedTopics.length > 0) {
      return this.footerTopicTab === 'recommended'
        ? this.detail.recommendedTopics
        : this.detail.relatedTopics;
    }
    if (this.detail.relatedTopics.length > 0) {
      return this.detail.relatedTopics;
    }
    if (this.detail.recommendedTopics.length > 0) {
      return this.detail.recommendedTopics;
    }
    return this.detail.suggestedTopics;
  }

  private isTopicClosedOrArchived(): boolean {
    return this.detail !== null && (this.detail.closed || this.detail.archived);
  }

  /**
   * 仅当确定无回复（唯一帖且为 1 楼，无未加载尾部）时显示零回复提示；
   * 由零参 `@Builder` 直接读取 `this.*` 以保证响应式更新。
   */
  private hasZeroRepliesEmptyState(): boolean {
    const posts: PostItem[] = this.filteredDisplayPosts();
    const noRepliesPresent: boolean = posts.length === 0 || (posts.length === 1 && posts[0].postNumber === 1);
    return !this.loading &&
      !this.filterSwitching &&
      !this.loadingLater &&
      noRepliesPresent &&
      this.laterUnloadedIds().length === 0 &&
      (this.totalFloorCount() <= 1 || this.filterMode !== 'all');
  }

  private stripTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -6 }))
      .animation({ duration: 170, curve: Curve.EaseOut });
  }

  private pillDropTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -8 }))
      .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation({ duration: 180, curve: Curve.EaseOut });
  }

  private fabPillTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 8 }))
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
      .animation({ duration: 180, curve: Curve.EaseOut });
  }

  private modalScrimTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private modalCardTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
      .animation({ duration: 180, curve: Curve.EaseOut });
  }

  private modeTitleLabel(): string {
    if (this.filterMode === 'summary') {
      return LinDoCopy.READER_TITLE_SUMMARY;
    }
    if (this.filterMode === 'only_op') {
      return LinDoCopy.READER_TITLE_ONLY_OP;
    }
    if (this.filterMode === 'only_me') {
      return '只看自己';
    }
    return LinDoCopy.READER_TITLE_ALL;
  }

  @Builder
  private suggestedTopicRowItem(st: TopicSummary, isLast: boolean) {
    Column() {
      Row({ space: 10 }) {
        SmartAvatar({
          avatarTemplate: st.originalPoster.avatarTemplate,
          animatedAvatar: st.originalPoster.animatedAvatar,
          motionEnabled: this.enableAnimations,
          scrollScope: 'reader',
          username: st.originalPoster.username,
          sizeVp: 28,
          palette: this.palette,
          onTap: () => {
            const uname: string = st.originalPoster.username.trim();
            if (uname.length > 0) {
              this.lastSuggestedAvatarTapAtMs = Date.now();
              this.onInspectUser(uname);
            }
          }
        })
        Column({ space: 3 }) {
          TopicTitleText({
            title: st.title,
            fancyTitle: st.fancyTitle,
            fontSizeVp: 14 * this.fontScale,
            fontWeightVal: FontWeight.Medium,
            lineHeightVp: 20 * this.fontScale,
            fontColorVal: this.palette.inkPrimary,
            maxLinesVal: 2
          })
            .width('100%')

          Text(this.suggestedCategoryLabel(st) + ' · ' + Math.max(0, st.postsCount - 1).toString() + ' 回复')
            .fontSize(11.5)
            .fontColor(this.palette.inkTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor(withHexAlpha(this.palette.subtleSurface, '8C'))
      .border({ width: 0.5, color: this.palette.hairline })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (Math.abs(Date.now() - this.lastSuggestedAvatarTapAtMs) < 160) {
          return;
        }
        this.onOpenTopicFloor(st.id, 1);
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: isLast ? 14 : 8 })
  }

  @Builder
  private footerTopicsHeaderBar() {
    if (this.hasDualFooterTopicTabs()) {
      Row({ space: 6 }) {
        Text('相关话题')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.footerTopicTab === 'related' ? this.palette.inkPrimary : this.palette.inkTertiary)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(this.footerTopicTab === 'related' ? this.palette.subtleSurface : Color.Transparent)
          .onClick(() => {
            this.footerTopicTab = 'related';
          })

        Text('推荐')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.footerTopicTab === 'recommended' ? this.palette.inkPrimary : this.palette.inkTertiary)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(this.footerTopicTab === 'recommended' ? this.palette.subtleSurface : Color.Transparent)
          .onClick(() => {
            this.footerTopicTab = 'recommended';
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    } else {
      Text(this.singleFooterHeadingLabel())
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.inkSecondary)
        .width('100%')
    }
  }

  @Builder
  private suggestedTopicsFooterSection() {
    Column({ space: 8 }) {
      Row() {
        this.footerTopicsHeaderBar()
      }
      .width('100%')
      .padding({ left: 4, top: 6 })

      ForEach(this.suggestedTopicsList(), (st: TopicSummary, sIdx: number) => {
        this.suggestedTopicRowItem(st, sIdx === this.suggestedTopicsList().length - 1)
      }, (st: TopicSummary) => 'sug_' + this.footerTopicTab + '_' + st.id.toString())
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14 })
  }

  @Builder
  private endOfListFooterSection() {
    Column() {
      Row({ space: 6 }) {
        if (this.loadingLater || this.filterSwitching) {
          LinDoMascot({
            state: 'loading',
            compact: true,
            sizeVp: 22,
            animate: true,
            enableAnimations: this.enableAnimations,
            appIconArtwork: this.appIconArtwork,
            isDark: this.palette.isDark
          })
          Text(this.filterSwitching ? '切换筛选…' : '加载中…')
            .fontSize(12.2)
            .fontColor(this.palette.inkSecondary)
          LinDoWaveDots({
            colorHex: this.palette.inkSecondary,
            dotSizeVp: 3.5,
            enableAnimations: this.enableAnimations
          })
        } else if (this.laterNeedsVerify) {
          Row({ space: 6 }) {
            LinDoIcon({ name: 'ShieldCheck', sizeVp: 14, color: this.palette.brandGold })
            Text('验证后继续加载')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.activeChipText)
          }
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.onTriggerVerify();
          })
        } else if (this.laterError.length > 0 && this.laterUnloadedIds().length > 0) {
          Row({ space: 6 }) {
            Text(this.laterError)
              .fontSize(12.5)
              .fontColor(this.palette.inkSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('重试')
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(this.palette.activeChipText)
          }
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.loadLaterBatch();
          })
        } else if (this.laterUnloadedIds().length > 0) {
          Row({ space: 4 }) {
            Text('加载更多')
              .fontSize(12.5)
              .fontColor(this.palette.inkSecondary)
            LinDoIcon({ name: 'ChevronDown', sizeVp: 13, color: this.palette.inkTertiary })
          }
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.loadLaterBatch();
          })
        } else if (this.hasZeroRepliesEmptyState()) {
          Row({ space: 0 }) {
            LinDoMascot({
              state: 'empty',
              compact: true,
              sizeVp: 20,
              animate: false,
              appIconArtwork: this.appIconArtwork,
              isDark: this.palette.isDark
            })
            Column().width(7)
            if (this.filterMode === 'only_op') {
              Text('楼主暂无更多发言').fontSize(12.5).fontColor(this.palette.inkTertiary)
              Text(' · ').fontSize(12.5).fontColor(withHexAlpha(this.palette.inkTertiary, '80'))
              Text('查看全部')
                .fontSize(12.5)
                .fontColor(this.palette.activeChipText)
                .onClick(() => {
                  this.switchFilterMode('all');
                })
            } else if (this.filterMode === 'only_me') {
              Text(
                this.detail !== null &&
                  this.detail.posts.length > 0 &&
                  this.detail.posts[0].postNumber === 1 &&
                  this.currentUsername.trim().length > 0 &&
                  this.detail.posts[0].username.trim().toLowerCase() === this.currentUsername.trim().toLowerCase()
                  ? '你在此话题暂无更多发言'
                  : '你在此话题暂无发言'
              ).fontSize(12.5).fontColor(this.palette.inkTertiary)
              Text(' · ').fontSize(12.5).fontColor(withHexAlpha(this.palette.inkTertiary, '80'))
              Text('查看全部')
                .fontSize(12.5)
                .fontColor(this.palette.activeChipText)
                .onClick(() => {
                  this.switchFilterMode('all');
                })
            } else if (this.filterMode === 'summary') {
              Text('暂无精选热门回复').fontSize(12.5).fontColor(this.palette.inkTertiary)
              Text(' · ').fontSize(12.5).fontColor(withHexAlpha(this.palette.inkTertiary, '80'))
              Text('查看全部')
                .fontSize(12.5)
                .fontColor(this.palette.activeChipText)
                .onClick(() => {
                  this.switchFilterMode('all');
                })
            } else if (this.isTopicClosedOrArchived()) {
              Text('暂无回复 · 话题已关闭')
                .fontSize(12.5)
                .fontColor(this.palette.inkTertiary)
            } else {
              Text('暂无回复').fontSize(12.5).fontColor(this.palette.inkTertiary)
              Text(' · ').fontSize(12.5).fontColor(withHexAlpha(this.palette.inkTertiary, '80'))
              Text('写下第一条')
                .fontSize(12.5)
                .fontColor(this.palette.brandGold)
                .onClick(() => {
                  if (this.detail === null) {
                    return;
                  }
                  if (!this.isLoggedIn) {
                    this.onRequireLogin();
                    return;
                  }
                  this.markLiveReplyActive();
                  this.onOpenComposerReply(this.detail.id, 0, '', '');
                })
            }
          }
          .alignItems(VerticalAlign.Center)
        } else if (this.filteredDisplayPosts().length <= 1 && this.totalFloorCount() > 1) {
          Text('重新加载全部回复 (' + Math.max(0, this.totalFloorCount() - 1).toString() + ')')
            .fontSize(12.5)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .onClick(() => {
              this.refreshTopicInPlace(false);
            })
        } else {
          // 1:1 对齐 Android `LinearPulseLoadingFooter` atEnd + 26vp 尾部增量刷新圆钮
          Row({ space: 8 }) {
            Column()
              .width(24)
              .height(0.5)
              .backgroundColor(this.palette.hairline)
            LinDoMascot({
              state: this.tailRefreshing ? 'refreshing' : 'end',
              compact: true,
              sizeVp: 22,
              animate: this.tailRefreshing,
              enableAnimations: this.enableAnimations,
              appIconArtwork: this.appIconArtwork,
              isDark: this.palette.isDark
            })
            Text(
              this.tailRefreshing
                ? '检查更新中'
                : (this.tailRefreshFeedback.length > 0 ? this.tailRefreshFeedback : LinDoCopy.NO_MORE)
            )
              .fontSize(12.2)
              .fontColor(
                this.tailRefreshing || this.tailRefreshFeedback.length > 0
                  ? this.palette.activeChipText
                  : this.palette.inkTertiary
              )
            Column()
              .width(24)
              .height(0.5)
              .backgroundColor(this.palette.hairline)
            if (this.filterMode === 'all') {
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({
                  name: 'Refresh',
                  sizeVp: 14,
                  color: this.tailRefreshing ? this.palette.brandGold : this.palette.inkSecondary
                })
              }
              .width(36)
              .height(36)
              .accessibilityText('检查新回复')
              .onClick(() => {
                this.refreshTailIncremental();
              })
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding(this.hasZeroRepliesEmptyState()
        ? { left: 24, right: 24, top: 34, bottom: 24 }
        : { top: 18 })
    }
    .width('100%')
    .padding({ bottom: (!this.loading && this.laterUnloadedIds().length === 0 && this.suggestedTopicsList().length > 0) ? 0 : 14 })
  }

  @Builder
  private optionalReaderActions() {
    if (this.canShowQuickEditOp()) {
      Button() {
        Row({ space: 5 }) {
          LinDoIcon({ name: 'Edit', sizeVp: 15, color: this.palette.brandGold })
          Text(this.loadingOpForEdit ? '加载…' : '主贴')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
        }
      }
      .type(ButtonType.Capsule)
      .accessibilityText('编辑主贴')
      .enabled(!this.loadingOpForEdit)
      .height(44)
      .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
      .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
      .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
      .padding({ left: 10, right: 10 })
      .onClick(() => {
        this.triggerQuickEditOp();
      })
    }

    if (this.shouldShowJumpToFirstComment()) {
      JumpToFirstCommentPill({
        palette: this.readerPalette(),
        pillEnabled: !this.filterSwitching && !this.fetchingJumpWindow,
        onTap: () => {
          this.dismissResumedBanner();
          this.jumpToFloor(this.firstReplyFloorNumber(), 1);
        }
      })
    }

    if (this.shouldShowMiniTimeline()) {
      LindoReaderMiniTimelinePill({
        palette: this.readerPalette(),
        createdAtText: this.timelineCreatedAtText(),
        currentFloor: this.displayReadingFloor,
        totalFloorCount: this.totalFloorCount(),
        lastPostedAtText: this.timelineLastPostedAtText(),
        onTap: () => {
          this.showFloorNavigator = true;
        }
      })
    }
  }

  @Builder
  private renderDetailMain() {
    Stack({ alignContent: Alignment.Top }) {
      // Full-bleed post viewport: posts scroll behind translucent top and bottom floating capsules.
      Column() {
        if (this.loading && this.detail === null) {
          Column() {
            LinDoLoadingIndicator({
              label: LinDoCopy.LOADING,
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              compact: false,
              appIconArtwork: this.appIconArtwork
            })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.topBarClearanceVp(), bottom: this.viewportBottomVp() })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if ((this.errorMessage.length > 0 || this.challengeRequired) && this.detail === null) {
          Column({ space: 12 }) {
            LinDoLoadFailure({
              message: this.errorMessage.length > 0 ? this.errorMessage : '需要完成站点安全验证',
              actionLabel: LinDoCopy.RETRY,
              palette: this.palette,
              compact: false,
              challengeRequired: this.challengeRequired,
              echRoutingMode: this.echRoutingMode,
              enableNetworkSwitch: true,
              onRetry: () => {
                this.onReload();
              },
              onVerify: () => {
                this.onTriggerVerify();
              },
              onSwitchModeAndRetry: (nextMode: string) => {
                this.onSwitchNetworkModeAndRetry(nextMode);
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.topBarClearanceVp(), bottom: this.viewportBottomVp() })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.detail === null) {
          Stack({ alignContent: Alignment.TopStart }) {
            ReaderEmptyState({
              palette: this.palette,
              appIconArtwork: this.appIconArtwork,
              hideMascot: this.hideMascot
            })
            if (this.isWideSplit && !(this.keepOpenTopics && this.openTopics.length > 0)) {
              Stack() {
                this.titleCapsuleBackground(42, 21)
                Button() {
                  LinDoIcon({
                    name: this.feedCollapsed ? 'PanelLeftOpen' : 'PanelLeftClose',
                    sizeVp: 21,
                    color: this.feedCollapsed ? this.palette.brandGold : this.palette.inkSecondary
                  })
                }
                .type(ButtonType.Circle)
                .width(42)
                .height(42)
                .backgroundColor(Color.Transparent)
                .accessibilityGroup(true)
                .accessibilityText(this.feedCollapsed ? '展开话题列表' : '收起话题列表')
                .focusable(true)
                .onClick(() => {
                  this.onToggleFeedPaneCollapse();
                })
              }
              .width(42)
              .height(42)
              .margin({ left: 12, top: this.topAvoidVp + 6 })
            }
          }
          .layoutWeight(1)
          .width('100%')
        } else {
          Refresh({ refreshing: $$this.pullRefreshing, builder: this.emptyRefreshBuilder() }) {
            List({ scroller: this.listScroller }) {
              // Item 0: 话题标题头部 + 标签 + 已解答跳转 + AI 总结
              ListItem() {
                this.topicHeaderCard()
              }

              // 安静型加载更早回复控件（平时 0vp，向上滑近首条自动加载 20 条）
              if (this.earlierUnloadedIds().length > 0) {
                ListItem() {
                  EarlierRepliesControl({
                    remainingCount: this.earlierUnloadedIds().length,
                    loadingEarlier: this.loadingEarlier,
                    errorMessage: this.earlierError,
                    needsVerification: this.earlierNeedsVerify,
                    enabledControl: !this.loadingEarlier,
                    palette: this.palette,
                    enableAnimations: this.enableAnimations,
                    onRetry: () => {
                      this.loadEarlierBatch();
                    },
                    onVerify: () => {
                      this.onTriggerVerify();
                    }
                  })
                }
              }

              LazyForEach(this.postDataSource, (entry: ReaderPostRowEntry) => {
                ListItem() {
                  Column() {
                    Column() {
                      PostFloorCard({
                        post: this.resolveLivePostById(entry.post.id, entry.post),
                        topicId: this.detail !== null ? this.detail.id : 0,
                        opUsername: this.detail !== null ? this.detail.opUsername : '',
                        lastReadPostNumber: this.detail !== null ? this.detail.lastReadPostNumber : 0,
                        topicArchived: this.detail !== null ? this.detail.archived : false,
                        topicClosedForReply: this.detail !== null ? (this.detail.closed && !this.isStaffUser) : false,
                        palette: this.readerPalette(),
                        fontScale: this.fontScale,
                        highlighted: (this.highlightedPostNumber > 0 && entry.post.postNumber === this.highlightedPostNumber) ||
                          (this.localHighlightFloor > 0 && entry.post.postNumber === this.localHighlightFloor),
                        isLoggedIn: this.isLoggedIn,
                        currentUserId: this.currentUserId,
                        currentUsername: this.currentUsername,
                        searchKeyword: this.showSearchStrip ? this.searchKeyword : '',
                        repliedPost: this.findLoadedPostByNumber(this.resolveLivePostById(entry.post.id, entry.post).replyToPostNumber),
                        localChildReplies: this.findLocalChildReplies(entry.post.postNumber),
                        bottomAvoidVp: this.bottomAvoidVp,
                        enableAnimations: this.enableAnimations,
                        flatPostStreamLayout: this.flatPostStreamLayout,
                        expandFloorRepliesByDefault: this.expandFloorRepliesByDefault,
                        showPostSignatures: this.showPostSignatures,
                        playAnimatedSignatures: this.playAnimatedSignatures,
                        resolveStreamIds: this.resolveDetailStreamIds,
                        immersiveReaderActive: this.immersiveReaderActive,
                        bodyFontFamily: resolveImmersiveFontFamilyName(this.immersiveReaderActive, this.readerFontFamily),
                        bodyFontDeltaFp: resolveImmersiveFontDeltaFp(this.immersiveReaderActive, this.readerFontStep),
                        paneWidthVp: this.effectivePaneWidthVp(),
                        showExactPostTime: this.showExactPostTime,
                        compactAdjacentReplyQuote: this.compactAdjacentReplyQuote,
                        previousPostNumber: this.previousLoadedPostNumber(entry.post.postNumber),
                        externalChildRepliesExpanded: this.isInlineExpandedForPost(entry.post.id),
                        onToggleChildRepliesExpanded: (pid: number, expanded: boolean) => {
                          this.recordUserInlineExpanded(pid, expanded);
                        },
                        onToggleLike: (p: PostItem, reactionId: string) => {
                          this.handleTogglePostLike(p, reactionId);
                        },
                        onToggleBookmark: (p: PostItem) => {
                          if (!this.isLoggedIn) {
                            this.onRequireLogin();
                            return;
                          }
                          this.bookmarkEditorTarget = BookmarkEditorTarget.fromPost(p, this.detail !== null ? this.detail.id : 0);
                        },
                        onOpenBookmarkReminder: (p: PostItem) => {
                          if (!this.isLoggedIn) {
                            this.onRequireLogin();
                            return;
                          }
                          this.bookmarkEditorTarget = BookmarkEditorTarget.fromPost(p, this.detail !== null ? this.detail.id : 0);
                        },
                        onToggleAcceptAnswer: (p: PostItem) => {
                          this.handleToggleAcceptAnswer(p);
                        },
                        onBoostChanged: (pid: number, deletedId: number) => {
                          this.handleBoostMutation(pid, deletedId);
                        },
                        onPollsUpdated: (pid: number, nextPolls: PollModel[]) => {
                          this.handlePostPollsUpdated(pid, nextPolls);
                        },
                        onInspectRevisions: (p: PostItem) => {
                          this.revisionsPost = p;
                        },
                        onInspectReactionUsers: (p: PostItem) => {
                          this.reactionUsersPost = p;
                        },
                        onFlagPost: (p: PostItem) => {
                          this.flagPost = p;
                        },
                        onReplyFloor: (p: PostItem, quotedText: string) => {
                          if (!this.isLoggedIn) {
                            this.onRequireLogin();
                            return;
                          }
                          if (this.detail !== null) {
                            this.markLiveReplyActive();
                            this.onOpenComposerReply(this.detail.id, p.postNumber, p.username, quotedText);
                          }
                        },
                        onEditPost: (p: PostItem) => {
                          this.onOpenComposerEdit(p);
                        },
                        onDeletePost: (p: PostItem) => {
                          this.pendingDeletePost = p;
                        },
                        onInspectUser: (u: string) => {
                          this.onInspectUser(u);
                        },
                        onInspectBadge: (b: GrantedBadgeItem) => {
                          this.inspectedBadge = b;
                        },
                        onJumpToFloor: (targetPnum: number, returnPnum: number) => {
                          this.jumpToFloor(targetPnum, returnPnum);
                        },
                        onOpenTopicFloor: (tid: number, pnum: number) => {
                          if (this.detail !== null && (tid === 0 || tid === this.detail.id)) {
                            this.jumpToFloor(pnum, this.resolveLivePostById(entry.post.id, entry.post).postNumber);
                          } else {
                            this.onOpenTopicFloor(tid, pnum);
                          }
                        },
                        onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
                          this.onOpenInternalRoute(route);
                        },
                        onOpenExternalUrl: (url: string) => {
                          this.openExternalOrSpecialUrl(url);
                        },
                        onOpenImages: (imgs: RichImageItem[], imgIdx: number) => {
                          this.resolveTopicExpandedImages(imgs, imgIdx);
                        },
                        onChallengeRequired: () => {
                          this.onTriggerVerify();
                        },
                        onRequireLogin: () => {
                          this.onRequireLogin();
                        },
                        onToast: (msg: string) => {
                          this.onToast(msg);
                        }
                      })
                    }
                    .width('100%')
                    .opacity(this.filterSwitching && entry.post.postNumber > 1 ? 0.48 : 1.0)

                    // 1 楼下方话题概览卡 (`LindoTopicMapCard`) + 脚部筛选栏
                    if (entry.post.postNumber === 1) {
                      if (!this.immersiveReaderActive && this.detail !== null && this.detail.archetype !== 'private_message') {
                        LindoTopicMapCard({
                          detail: this.detail,
                          postCount: this.totalFloorCount(),
                          palette: this.readerPalette(),
                          enableAnimations: this.enableAnimations,
                          onInspectUser: (u: string) => {
                            this.onInspectUser(u);
                          },
                          onOpenUrl: (url: string) => {
                            const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(url);
                            if (route !== null) {
                              if (route.kind === 'topic') {
                                this.onOpenTopicFloor(route.topicId, route.postNumber);
                              } else if (route.kind === 'user' && route.username.length > 0) {
                                this.onInspectUser(route.username);
                              } else {
                                this.onOpenInternalRoute(route);
                              }
                            } else {
                              this.openExternalOrSpecialUrl(url);
                            }
                          }
                        })
                      }
                      this.firstPostFilterStrip()
                    }

                    // 跳楼造成的中间未加载楼层缝隙展开条
                    if (this.middleGapIdsAfterPost(entry.post.id).length > 0) {
                      Row({ space: 6 }) {
                        if (this.loadingGapKeys.includes(this.middleGapKeyForPost(entry.post.id))) {
                          LinDoWaveDots({
                            colorHex: this.palette.inkSecondary,
                            dotSizeVp: 3.5,
                            enableAnimations: this.enableAnimations
                          })
                          Text('正在加载中间楼层…')
                            .fontSize(12.5)
                            .fontColor(this.palette.inkSecondary)
                        } else if (this.failedGapKeys.includes(this.middleGapKeyForPost(entry.post.id))) {
                          LinDoIcon({ name: 'ChevronDown', sizeVp: 14, color: this.palette.activeChipText })
                          Text('加载失败，点击重试 (剩余 ' + this.middleGapIdsAfterPost(entry.post.id).length.toString() + ' 层)')
                            .fontSize(12.5)
                            .fontColor(this.palette.activeChipText)
                        } else {
                          LinDoIcon({ name: 'ChevronDown', sizeVp: 14, color: this.palette.inkSecondary })
                          Text('展开中间 ' + this.middleGapIdsAfterPost(entry.post.id).length.toString() + ' 层未加载回复')
                            .fontSize(12.5)
                            .fontColor(this.palette.inkSecondary)
                        }
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 42 })
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .backgroundColor(withHexAlpha(this.palette.subtleSurface, '80'))
                      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
                      .onClick(() => {
                        this.loadMiddleGapAfterPost(entry.post.id);
                      })
                    }
                  }
                }
              }, (entry: ReaderPostRowEntry) => entry.renderKey)

              ListItem() {
                this.endOfListFooterSection()
              }

              if (!this.loading && this.laterUnloadedIds().length === 0 && this.suggestedTopicsList().length > 0) {
                ListItem() {
                  Row() {
                    this.footerTopicsHeaderBar()
                  }
                  .width('100%')
                  .padding({ left: 20, right: 16, top: 14, bottom: 8 })
                }

                ForEach(this.suggestedTopicsList(), (st: TopicSummary, sIdx: number) => {
                  ListItem() {
                    this.suggestedTopicRowItem(st, sIdx === this.suggestedTopicsList().length - 1)
                  }
                }, (st: TopicSummary) => 'sug_' + this.footerTopicTab + '_' + st.id.toString())
              }
            }
            .width('100%')
            .height('100%')
            .padding({ left: this.effectiveHorizontalInsetVp(), right: this.effectiveHorizontalInsetVp() })
            .contentStartOffset(this.listStartOffsetVp())
            .contentEndOffset(this.listEndOffsetVp())
            .backgroundColor(this.readerPalette().cardSurface)
            .cachedCount(HARMONY_READER_CACHED_COUNT)
            .friction(HARMONY_LIST_FRICTION)
            .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down) {
                this.markUserScrolled();
                this.userScrolledTopic = true;
                this.scrollSettleSeq += 1;
                this.suppressAutoLoadEarlierUntilMs = 0;
                this.floorPersistReady = true;
                this.dismissResumedBanner();
              }
            })
            .onScrollStart(() => {
              this.setReaderScrolling(true);
              if (this.floorPersistReady && Date.now() >= this.suppressAutoLoadEarlierUntilMs) {
                this.userScrolledTopic = true;
              }
            })
            .onScrollFrameBegin((offset: number, _state: ScrollState) => {
              if ((this.immersiveReaderActive || this.focusScrollAutoHide) && Math.abs(offset) > 0.5) {
                if ((offset > 0 && this.immersiveScrollAccumVp < 0) || (offset < 0 && this.immersiveScrollAccumVp > 0)) {
                  this.immersiveScrollAccumVp = 0;
                }
                this.immersiveScrollAccumVp += offset;
                if (this.immersiveScrollAccumVp > 28 && this.immersiveChromeVisible && this.firstVisibleIdx > 0) {
                  this.immersiveChromeVisible = false;
                  this.immersiveScrollAccumVp = 0;
                } else if (this.immersiveScrollAccumVp < -22 && !this.immersiveChromeVisible) {
                  this.immersiveChromeVisible = true;
                  this.immersiveScrollAccumVp = 0;
                }
              }
              return { offsetRemain: offset };
            })
            .onScrollIndex((firstIdx: number, lastIdx: number) => {
              if (!this.paneActive || !this.appInForeground) {
                return;
              }
              this.markUserScrolled();
              this.firstVisibleIdx = firstIdx;
              if ((this.immersiveReaderActive || this.focusScrollAutoHide) && firstIdx === 0 && !this.immersiveChromeVisible) {
                this.immersiveChromeVisible = true;
              }
              const curEarlierLen: number = this.earlierUnloadedIds().length;
              if (
                firstIdx <= 1 &&
                curEarlierLen > 0 &&
                !this.loadingEarlier &&
                !this.fetchingJumpWindow &&
                Date.now() >= this.suppressAutoLoadEarlierUntilMs &&
                this.earlierError.length === 0 &&
                !this.earlierNeedsVerify
              ) {
                this.loadEarlierBatch();
              }
              const visible: number[] = [];
              const headerOffset: number = curEarlierLen > 0 ? 2 : 1;
              const dataCount: number = this.postDataSource.totalCount();
              for (let li = firstIdx; li <= lastIdx; li++) {
                const pIdx: number = li - headerOffset;
                if (pIdx >= 0 && pIdx < dataCount) {
                  visible.push(this.postDataSource.getData(pIdx).post.postNumber);
                }
              }
              if (!this.listScrolling && this.appInForeground && this.paneActive && this.isLoggedIn && this.timingTopicId > 0) {
                this.accrueVisibleReading(Date.now());
              }
              this.visibleFloors = visible;
              if (visible.length > 0) {
                const bottomPnum: number = visible[visible.length - 1];
                this.visibleBottomFloor = bottomPnum;
                const anchorFloor: number = (firstIdx === 0 && curEarlierLen === 0) ? 1 : visible[0];
                this.recordCurrentReadingFloor(anchorFloor, false);
                if (this.showResumedBanner && this.floorPersistReady && Math.abs(anchorFloor - this.resumedBannerFloor) >= 2) {
                  this.dismissResumedBanner();
                }
                if (this.pendingNewReplyCount > 0 && this.pendingNewReplyFirstFloor > 0 && bottomPnum >= this.pendingNewReplyFirstFloor) {
                  this.pendingNewReplyCount = 0;
                  this.pendingNewReplyFirstFloor = 0;
                }
              }
              this.syncDisplayReadingFloor();
            })
            .onScrollStop(() => {
              this.setReaderScrolling(false);
              if (this.appInForeground && this.paneActive && this.isLoggedIn && this.timingTopicId > 0) {
                this.accrueVisibleReading(Date.now());
              }
              this.markUserScrolled();
              this.syncDisplayReadingFloor();
              this.emitOpenTopicStateNow();
            })
            .onReachEnd(() => {
              if (this.laterUnloadedIds().length > 0 && !this.loadingLater && this.laterError.length === 0 && !this.laterNeedsVerify) {
                this.loadLaterBatch();
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .clip(true)
          .id('reader_post_viewport')
          .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
          .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
          .pullToRefresh(true)
          .onOffsetChange((offset: number) => {
            this.updatePullOffset(offset);
          })
          .onStateChange((st: RefreshStatus) => {
            this.pullRefreshStatus = st;
            if (st === RefreshStatus.Inactive || st === RefreshStatus.Done) {
              this.pullDragPastThreshold = false;
            }
          })
          .onRefreshing(() => {
            this.armPullRefreshSafetyTimer();
            if (this.earlierUnloadedIds().length > 0) {
              this.loadEarlierBatch();
            } else {
              this.refreshTopicInPlace(true);
            }
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.readerPalette().canvas)
      .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
        const w: number = Number(newS.width);
        const h: number = Number(newS.height);
        if (Number.isFinite(w) && w > 0 && Math.abs(w - this.measuredPaneWidthVp) > 1) {
          this.measuredPaneWidthVp = w;
        }
        if (Number.isFinite(h) && h > 0 && Math.abs(h - this.measuredPaneHeightVp) > 4) {
          this.measuredPaneHeightVp = h;
        }
      })

      // Layer 0.5: 贴右侧边缘常驻纵向楼层滑轨（受 verticalFloorScrubber 开关控制，LD-200 松手防闪回）
      if (this.detail !== null && this.detail.posts.length > 0) {
        Stack({ alignContent: Alignment.End }) {
          EdgeVerticalFloorScrubber({
            enabledScrubber: this.verticalFloorScrubber && !this.showFloorNavigator && !this.loading && !this.filterSwitching,
            currentFloor: this.displayReadingFloor,
            totalFloors: this.totalFloorCount(),
            palette: this.readerPalette(),
            onJump: (target: number) => {
              this.dismissResumedBanner();
              const total: number = this.totalFloorCount();
              this.jumpToFloor(target, this.currentReadingFloor(), target <= 1 || target >= total);
            }
          })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // Layer 1: 沉浸模式使用极简单行悬浮顶栏替代常规顶栏；常规模式使用 42vp 毛玻璃顶栏 + 折行二级工具条 + 帖内搜索条
      if (this.immersiveReaderActive && this.detail !== null) {
        if (this.immersiveChromeVisible || this.showSecondaryStrip) {
          Column() {
            LindoImmersiveFloatingTopBar({
              palette: this.readerPalette(),
              topAvoidVp: this.topAvoidVp,
              horizontalInsetVp: this.effectiveHorizontalInsetVp(),
              showBackButton: this.showBackButton,
              enableAnimations: this.enableAnimations,
              onBack: () => {
                this.onBack();
              },
              onOpenSettings: () => {
                this.showImmersiveTypographySheet = true;
              },
              onExitImmersive: () => {
                this.setImmersiveReaderActive(false);
              }
            })
          }
          .width('100%')
          .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
            const h: number = Number(newS.height);
            if (Number.isFinite(h) && h > 0 && Math.abs(h - this.measuredTopBarHeightVp) > 1) {
              this.measuredTopBarHeightVp = h;
            }
          })
          .transition(this.stripTransition())
        }
      } else if (this.detail !== null || this.loading || this.errorMessage.length > 0 || (this.keepOpenTopics && this.openTopics.length > 0)) {
        Column() {
          Column() {
          Row({ space: 8 }) {
            if (this.showBackButton) {
              Stack() {
                this.titleCapsuleBackground(42, 21)
                Button() {
                  LinDoIcon({ name: 'ArrowLeft', sizeVp: 19, color: this.palette.inkPrimary })
                }
                .type(ButtonType.Circle)
                .width(42)
                .height(42)
                .backgroundColor(Color.Transparent)
                .id('reader_back')
                .accessibilityText('返回')
                .onClick(() => {
                  this.onBack();
                })
              }
              .width(42)
              .height(42)
            } else if (this.isWideSplit) {
              Stack() {
                this.titleCapsuleBackground(42, 21)
                Button() {
                  LinDoIcon({
                    name: this.feedCollapsed ? 'PanelLeftOpen' : 'PanelLeftClose',
                    sizeVp: 21,
                    color: this.feedCollapsed ? this.palette.brandGold : this.palette.inkSecondary
                  })
                }
                .type(ButtonType.Circle)
                .width(42)
                .height(42)
                .backgroundColor(Color.Transparent)
                .accessibilityGroup(true)
                .accessibilityText(this.feedCollapsed ? '展开话题列表' : '收起话题列表')
                .focusable(true)
                .onClick(() => {
                  this.onToggleFeedPaneCollapse();
                })
              }
              .width(42)
              .height(42)
            }

            Stack() {
              this.titleCapsuleBackground(this.readerTitlePillHeightVp,
                this.isShowTitleInBar() && this.expandTopBarTitle ? 20 : 21)
              Row({ space: 8 }) {
                Text(this.isShowTitleInBar() && this.detail !== null ? this.displayTopicTitle() : this.modeTitleLabel())
                  .fontSize(this.isShowTitleInBar() ? 14.2 : 14)
                  .lineHeight(19.5)
                  .fontWeight(this.isShowTitleInBar() ? FontWeight.Bold : 600)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(this.isShowTitleInBar() && this.expandTopBarTitle ? 6 : 1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.Start)
                  .layoutWeight(1)

                if (this.isWideSplit && !this.keepOpenTopics && this.detail !== null) {
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
                  }
                  .id('reader_split_close')
                  .accessibilityText('关闭话题')
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .onClick(() => {
                    this.onBack();
                  })
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 42 })
              .padding({
                left: 14,
                right: (this.isWideSplit && !this.keepOpenTopics && this.detail !== null) ? 6 : 14,
                top: this.isShowTitleInBar() && this.expandTopBarTitle ? 9 : 0,
                bottom: this.isShowTitleInBar() && this.expandTopBarTitle ? 9 : 0
              })
              .borderRadius(this.isShowTitleInBar() && this.expandTopBarTitle ? 20 : 21)
              .justifyContent(FlexAlign.Start)
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                if (this.isShowTitleInBar()) {
                  this.expandTopBarTitle = !this.expandTopBarTitle;
                } else {
                  try {
                    this.listScroller.scrollToIndex(0, true);
                  } catch (_err) {
                    // ignore if List scroller is not yet bound
                  }
                }
              })
              .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
                const height: number = Number(newSize.height);
                if (Number.isFinite(height) && height > 0 && Math.abs(height - this.readerTitlePillHeightVp) > 0.5) {
                  this.readerTitlePillHeightVp = height;
                }
              })
            }
            .layoutWeight(1)

            if (!(this.isShowTitleInBar() && this.expandTopBarTitle)) {
              Stack() {
                this.titleCapsuleBackground(42, 21)
                Row({ space: 1 }) {
                  Button() {
                    RefreshActionIcon({ palette: this.palette, sizeVp: 18.5, loading: this.inPlaceRefreshing || this.loading,
                      failed: this.lastRefreshFailed || this.errorMessage.length > 0 || this.challengeRequired,
                      animate: this.enableAnimations, resetKey: this.detail?.id ?? 0 })
                  }
                  .enabled(!this.inPlaceRefreshing && !this.loading)
                  .accessibilityText('刷新话题')
                  .type(ButtonType.Circle)
                  .width(36)
                  .height(36)
                  .backgroundColor(Color.Transparent)
                  .onClick(() => {
                    this.refreshTopicInPlace(false);
                  })

                  if (this.detail !== null) {
                    Button() {
                      LinDoIcon({
                        name: this.isTopicPinned ? 'PinFilled' : 'Pin',
                        sizeVp: 19,
                        color: this.isTopicPinned ? this.palette.brandGold : this.palette.inkSecondary
                      })
                    }
                    .accessibilityText(this.isTopicPinned ? '取消固定帖子' : '固定帖子')
                    .type(ButtonType.Circle)
                    .width(36)
                    .height(36)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      this.onTogglePinTopic();
                    })

                    Button() {
                      LinDoIcon({
                        name: this.detail.bookmarked ? 'BookmarkFilled' : 'Bookmark',
                        sizeVp: 19,
                        color: this.detail.bookmarked ? this.palette.brandGold : this.palette.inkSecondary
                      })
                    }
                    .accessibilityText(this.detail.bookmarked ? '编辑收藏' : '收藏')
                    .type(ButtonType.Circle)
                    .width(36)
                    .height(36)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      if (!this.isLoggedIn) {
                        this.onRequireLogin();
                        return;
                      }
                      if (this.detail === null) {
                        return;
                      }
                      if (!this.quickSilentBookmark) {
                        const existingBmId: number = this.detail.bookmarkId > 0
                          ? this.detail.bookmarkId
                          : DiscourseClient.getCachedTopicBookmarkId(this.detail.id);
                        this.bookmarkEditorTarget = BookmarkEditorTarget.fromTopicHeader(
                          this.detail.id,
                          this.detail,
                          this.detail.bookmarked,
                          existingBmId,
                          this.detail.bookmarkName,
                          this.detail.bookmarkReminderAtIso
                        );
                        return;
                      }
                      if (this.detail.bookmarked) {
                        this.confirmUnbookmarkTopic = true;
                      } else {
                        this.toggleTopicBookmark();
                      }
                    })

                    Button() {
                      LinDoIcon({
                        name: 'MoreHoriz',
                        sizeVp: 19,
                        color: this.showSecondaryStrip ? this.palette.brandGold : this.palette.inkSecondary
                      })
                    }
                    .id('reader_more_actions')
                    .accessibilityText('更多操作')
                    .type(ButtonType.Circle)
                    .width(36)
                    .height(36)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      this.showSecondaryStrip = !this.showSecondaryStrip;
                    })
                  }
                }
                .height(42)
                .padding({ left: 4, right: 4 })
                .borderRadius(21)
                .alignItems(VerticalAlign.Center)
              }
              .width(this.detail === null ? 44 : 155)
              .height(42)
              .transition(this.stripTransition())
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)

          if (this.showSecondaryStrip && this.detail !== null) {
            Column() {
              Flex({
                wrap: FlexWrap.Wrap,
                space: { main: LengthMetrics.vp(14), cross: LengthMetrics.vp(8) }
              }) {
                if (this.canShowQuickEditOp()) {
                  SecondaryToolChip({
                    iconName: 'Edit',
                    label: this.loadingOpForEdit ? '加载主贴…' : '编辑主贴',
                    active: true,
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      this.triggerQuickEditOp();
                    }
                  })
                }
                SecondaryToolChip({
                  iconName: 'BookOpen',
                  label: this.immersiveReaderActive ? '退出沉浸' : '沉浸阅读',
                  active: this.immersiveReaderActive,
                  palette: this.palette,
                  onTap: () => {
                    this.showSecondaryStrip = false;
                    this.setImmersiveReaderActive(!this.immersiveReaderActive);
                  }
                })
                  if (this.detail.posts.length > 0) {
                    SecondaryToolChip({
                      iconName: 'Download',
                      label: '导出',
                      active: false,
                      palette: this.palette,
                      onTap: () => {
                        this.showSecondaryStrip = false;
                        this.showTopicExportSheet = true;
                      }
                    })
                  }
                  SecondaryToolChip({
                    iconName: 'User',
                    label: this.filterMode === 'only_op' ? '查看全部楼层' : '只看楼主',
                    active: this.filterMode === 'only_op',
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      this.switchFilterMode(this.filterMode === 'only_op' ? 'all' : 'only_op');
                    }
                  })
                  SecondaryToolChip({
                    iconName: 'UserSelected',
                    label: this.filterMode === 'only_me' ? '查看全部楼层' : '只看自己',
                    active: this.filterMode === 'only_me',
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      this.switchFilterMode(this.filterMode === 'only_me' ? 'all' : 'only_me');
                    }
                  })
                  SecondaryToolChip({
                    iconName: this.detail.notificationLevel >= 2 ? 'BellSelected' : 'Bell',
                    label: this.detail.notificationLevel === 3
                      ? '已关注话题'
                      : (this.detail.notificationLevel === 2 ? '追踪话题' : (this.detail.notificationLevel === 0 ? '已免扰' : '订阅话题')),
                    active: this.detail.notificationLevel >= 2,
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      if (!this.isLoggedIn) {
                        this.onRequireLogin();
                        return;
                      }
                      this.showNotifDialog = true;
                    }
                  })
                  if (this.isPrivateMessage() && this.isLoggedIn) {
                    SecondaryToolChip({
                      iconName: 'User',
                      label: '私信成员',
                      active: this.showPmMembers,
                      palette: this.palette,
                      onTap: () => {
                        this.showSecondaryStrip = false;
                        this.showPmMembers = true;
                      }
                    })
                    SecondaryToolChip({
                      iconName: this.isPmArchived() ? 'Inbox' : 'Archive',
                      label: this.pmArchiveBusy ? '处理中…' : (this.isPmArchived() ? '移回收件箱' : '归档私信'),
                      active: this.isPmArchived(),
                      palette: this.palette,
                      onTap: () => {
                        this.showSecondaryStrip = false;
                        this.togglePrivateMessageArchive();
                      }
                    })
                  }
                  SecondaryToolChip({
                    iconName: this.copiedLink ? 'Check' : 'Link',
                    label: this.copiedLink ? '已复制链接' : '复制链接',
                    active: this.copiedLink,
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      this.copyTopicLink();
                    }
                  })
                  SecondaryToolChip({
                    iconName: 'Globe',
                    label: '网页原帖',
                    active: false,
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      if (this.detail !== null) {
                        this.onOpenInWeb('https://linux.do/t/topic/' + this.detail.id.toString(), this.detail.title);
                      }
                    }
                  })
                  if (this.hasTopicToc()) {
                    SecondaryToolChip({
                      iconName: 'ListBullet',
                      label: '目录',
                      active: false,
                      palette: this.palette,
                      onTap: () => {
                        this.showSecondaryStrip = false;
                        this.showTocDialog = true;
                      }
                    })
                  }
                  SecondaryToolChip({
                    iconName: 'Search',
                    label: '帖内搜索',
                    active: this.showSearchStrip,
                    palette: this.palette,
                    onTap: () => {
                      this.showSecondaryStrip = false;
                      this.showSearchStrip = !this.showSearchStrip;
                      if (!this.showSearchStrip) {
                        this.searchKeyword = '';
                        this.localHighlightFloor = 0;
                      }
                    }
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            }
            .width('calc(100% - 24vp)')
            .margin({ left: 12, right: 12, top: 6 })
            .borderRadius(this.palette.isLightweight ? 0 : 18)
            .backgroundColor(
              this.palette.isLightweight
                ? this.palette.elevatedCardSurface
                : (this.palette.isDark ? '#C7101217' : '#CCFAFBFD')
            )
            .backgroundBlurStyle(
              this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin,
              { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }
            )
            .border({ width: 0.65, color: this.palette.hairline })
            .shadow(
              this.palette.isLightweight
                ? undefined
                : { radius: 8, color: this.palette.isDark ? '#33000000' : '#0F0F172A', offsetX: 0, offsetY: 2 }
            )
            .id('reader_secondary_actions')
            .transition(this.stripTransition())
          }

          if (this.showSearchStrip) {
            Column() {
              Row({ space: 6 }) {
                LinDoIcon({ name: 'Search', sizeVp: 14, color: this.palette.inkTertiary })
                TextInput({ text: this.searchKeyword, placeholder: '在当前已加载楼层中搜索关键词…' })
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(13)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(Color.Transparent)
                  .onChange((val: string) => {
                    this.searchKeyword = val;
                    this.jumpSearchMatch(0);
                  })
                if (this.searchKeyword.trim().length > 0) {
                  Text(this.searchMatchCounterLabel())
                    .fontSize(11.5)
                    .fontColor(this.palette.inkSecondary)
                  Text('上一处')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.activeChipText)
                    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
                    .onClick(() => {
                      this.jumpSearchMatch(-1);
                    })
                  Text('下一处')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.activeChipText)
                    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
                    .onClick(() => {
                      this.jumpSearchMatch(1);
                    })
                }
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Close', sizeVp: 14, color: this.palette.inkSecondary })
                }
                .width(28)
                .height(28)
                .onClick(() => {
                  inputMethod.getController().stopInputSession().catch(() => {});
                  this.searchKeyword = '';
                  this.localHighlightFloor = 0;
                  this.showSearchStrip = false;
                })
              }
              .width('100%')
              .height(38)
              .padding({ left: 12, right: 8 })
              .borderRadius(18)
              .backgroundColor(
                this.palette.isLightweight
                  ? this.palette.elevatedCardSurface
                  : (this.palette.isDark ? '#C7101217' : '#CCFAFBFD')
              )
              .backgroundBlurStyle(
                this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin,
                { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }
              )
              .border({ width: 0.65, color: this.palette.hairline })
              .shadow(
                this.palette.isLightweight
                  ? undefined
                  : { radius: 8, color: this.palette.isDark ? '#33000000' : '#0F0F172A', offsetX: 0, offsetY: 2 }
              )
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 6 })
            .transition(this.stripTransition())
          }
          }
          .width('100%')
          .id('reader_top_toolbar')
          .visibility(
            this.focusScrollAutoHide &&
              this.detail !== null &&
              this.errorMessage.length === 0 &&
              !this.immersiveReaderActive &&
              !this.immersiveChromeVisible &&
              !this.showSecondaryStrip &&
              !this.showSearchStrip
              ? Visibility.None
              : Visibility.Visible
          )
          .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
            const h: number = Number(newS.height);
            if (Number.isFinite(h) && h > 0 && Math.abs(h - this.measuredTopBarHeightVp) > 1.5) {
              this.measuredTopBarHeightVp = h;
            }
          })

          // 顶部悬浮毛玻璃胶囊（1:1 对齐 Android：下拉刷新 / 原地刷新 / 刷新结果反馈 / 实时新回复提示）
          if (this.isPullOverlayActive() || this.refreshNotice.length > 0) {
            Row({ space: 6 }) {
              LinDoMascot({
                state: this.isPullOverlayActive() ? 'refreshing' : 'end',
                compact: true,
                sizeVp: 20,
                animate: this.isPullOverlayActive(),
                enableAnimations: this.enableAnimations,
                appIconArtwork: this.appIconArtwork,
                isDark: this.palette.isDark
              })
              Text(this.pullOverlayLabel())
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette.inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.isPullRefreshingNow()) {
                LinDoWaveDots({
                  colorHex: this.palette.inkSecondary,
                  dotSizeVp: 3.5,
                  enableAnimations: this.enableAnimations
                })
              }
            }
            .height(36)
            .padding({ left: 14, right: 14 })
            .margin({ top: 8, left: 12, right: 12 })
            .borderRadius(18)
            .attributeModifier(new TitleGlass(this.palette, this.palette.isLightweight ? this.palette.elevatedCardSurface :
              (this.palette.isDark ? '#D9161922' : '#E6FAFBFD'),
              { width: 0.65, color: this.palette.hairline },
              { radius: 10, color: this.palette.isDark ? '#44000000' : '#140F172A', offsetX: 0, offsetY: 2 }, false, false))
            .alignItems(VerticalAlign.Center)
            .transition(this.pillDropTransition())
          } else if (this.loadingEarlier) {
            Row() {
              EarlierRepliesLoadingPill({
                loadingEarlier: this.loadingEarlier,
                palette: this.palette,
                enableAnimations: this.enableAnimations
              })
            }
            .margin({ top: 8 })
            .justifyContent(FlexAlign.Center)
          } else if (this.pendingNewReplyCount > 0) {
            Row({ space: 5 }) {
              Text('↓ ' + this.pendingNewReplyCount.toString() + ' 条新回复')
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette.publishBtnContent)
            }
            .padding({ left: 13, right: 13, top: 6, bottom: 6 })
            .margin({ top: 8 })
            .borderRadius(999)
            .backgroundColor(this.palette.publishBtnBg)
            .shadow({ radius: 10, color: this.palette.isDark ? '#44000000' : '#1A0F172A', offsetX: 0, offsetY: 3 })
            .transition(this.pillDropTransition())
            .onClick(() => {
              const target: number = this.pendingNewReplyFirstFloor > 0
                ? this.pendingNewReplyFirstFloor
                : this.totalFloorCount();
              this.pendingNewReplyCount = 0;
              this.pendingNewReplyFirstFloor = 0;
              this.jumpToFloor(target, this.currentReadingFloor());
            })
          } else if (this.showResumedBanner && this.resumedBannerFloor > 1) {
            Row({ space: 10 }) {
              Text('已定位到上次查看的第 ' + this.resumedBannerFloor.toString() + ' 楼')
                .fontSize(12)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)
              Text('回主楼')
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette.activeChipText)
                .onClick(() => {
                  this.dismissResumedBanner();
                  this.jumpToFloor(1, 0, false, false);
                })
            }
            .height(34)
            .padding({ left: 14, right: 14 })
            .margin({ top: 8, left: 12, right: 12 })
            .borderRadius(17)
            .attributeModifier(new TitleGlass(this.palette, this.palette.isLightweight ? this.palette.elevatedCardSurface :
              (this.palette.isDark ? '#D9161922' : '#E6FAFBFD'),
              { width: 0.65, color: this.palette.hairline },
              { radius: 10, color: this.palette.isDark ? '#44000000' : '#140F172A', offsetX: 0, offsetY: 2 }, false, false))
            .alignItems(VerticalAlign.Center)
            .transition(this.pillDropTransition())
          }
        }
        .width('100%')
        .padding({ top: this.topAvoidVp + 6 })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // Layer 2: 右下角悬浮玻璃楼层胶囊 + 48vp 圆形编辑 FAB（软键盘弹出时自动隐藏，对齐 Android showReaderActions）
      if (this.detail !== null && this.keyboardHeightVp <= 0) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Column({ space: 6 }) {
            if (this.returnFloorNumber > 0) {
              Button() {
                Row({ space: 4 }) {
                  LinDoIcon({ name: 'ArrowLeft', sizeVp: 12.5, color: this.palette.inkPrimary })
                  Text('返回 ' + this.returnFloorNumber.toString() + ' 楼')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                }
              }
              .type(ButtonType.Capsule)
              .height(32)
              .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
              .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
              .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
              .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
              .padding({ left: 10, right: 10 })
              .transition(this.fabPillTransition())
              .onClick(() => {
                const target: number = this.returnFloorNumber;
                this.returnFloorNumber = 0;
                this.jumpToFloor(target, 0);
              })
            }

            if (this.usesTwoActionRows() && (this.canShowQuickEditOp() || this.shouldShowJumpToFirstComment())) {
              Row({ space: 8 }) {
                this.optionalReaderActions()
              }
              .alignItems(VerticalAlign.Center)
            }

            Row({ space: 8 }) {
              if (!this.usesTwoActionRows()) {
                this.optionalReaderActions()
              }

              TopicFloorCounterCapsule({
                palette: this.readerPalette(),
                capsuleEnabled: this.detail.posts.length > 0 && !this.filterSwitching && !this.fetchingJumpWindow,
                fetchingJumpWindow: this.fetchingJumpWindow,
                currentFloor: this.displayReadingFloor,
                totalFloorCount: this.totalFloorCount(),
                onOpenNavigator: () => {
                  this.showFloorNavigator = true;
                },
                onQuickJumpFloor: (targetFloor: number) => {
                  this.dismissResumedBanner();
                  const total: number = this.totalFloorCount();
                  this.jumpToFloor(targetFloor, this.currentReadingFloor(), targetFloor >= total);
                },
                onJumpToTop: () => {
                  this.jumpToTopFloor();
                },
                onJumpToBottom: () => {
                  this.dismissResumedBanner();
                  this.jumpToFloor(this.totalFloorCount(), 0, true, false);
                }
              })

              if (this.immersiveReaderActive) {
                if (this.quickImmersiveReader) {
                  Button() {
                    LinDoIcon({
                      name: 'BookOpen',
                      sizeVp: 19,
                      color: this.palette.brandGold
                    })
                  }
                  .type(ButtonType.Circle)
                  .accessibilityText('退出沉浸阅读')
                  .width(44)
                  .height(44)
                  .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
                  .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
                  .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
                  .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
                  .onClick(() => {
                    this.setImmersiveReaderActive(false);
                  })
                }
              } else if (this.detail.archived || (this.detail.closed && !this.isStaffUser)) {
                Row() {
                  Text(this.detail.archived ? LinDoCopy.TOPIC_ARCHIVED_LABEL : LinDoCopy.TOPIC_CLOSED_LABEL)
                    .fontSize(13)
                    .fontColor(this.palette.inkSecondary)
                }
                .height(44)
                .padding({ left: 12, right: 12 })
                .borderRadius(this.palette.isLightweight ? 0 : 22)
                .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
                .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
                .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
                .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  if (this.detail !== null) {
                    this.onToast(this.detail.archived ? LinDoCopy.TOPIC_ARCHIVED_LABEL : LinDoCopy.TOPIC_CLOSED_LABEL);
                  }
                })
              } else {
                // 悬浮回帖/沉浸配对胶囊：开启 quickImmersiveReader 时呈 `[ 沉浸 | 回帖 ]`，否则呈单圆回帖按钮（唯一 id: reader_reply_button）
                Row({ space: 0 }) {
                  if (this.quickImmersiveReader) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({
                        name: 'BookOpen',
                        sizeVp: 18,
                        color: this.palette.inkPrimary
                      })
                    }
                    .width(40)
                    .height(44)
                    .accessibilityText('沉浸阅读')
                    .onClick(() => {
                      this.setImmersiveReaderActive(true);
                    })

                    Column()
                      .width(0.5)
                      .height(18)
                      .backgroundColor(withHexAlpha(this.palette.hairline, this.palette.isDark ? 'B8' : 'D9'))
                  }

                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({
                      name: 'Edit',
                      sizeVp: 18.5,
                      color: this.palette.inkPrimary
                    })
                  }
                  .id('reader_reply_button')
                  .width(this.quickImmersiveReader ? 40 : 44)
                  .height(44)
                  .accessibilityText('回帖')
                  .onClick(() => {
                    if (this.detail === null) {
                      return;
                    }
                    if (!this.isLoggedIn) {
                      this.onRequireLogin();
                      return;
                    }
                    this.markLiveReplyActive();
                    this.onOpenComposerReply(this.detail.id, 0, this.detail.opUsername, '');
                  })
                }
                .height(44)
                .borderRadius(this.palette.isLightweight ? 0 : 22)
                .clip(true)
                .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
                .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
                .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
                .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
                .alignItems(VerticalAlign.Center)
              }
            }
            .alignItems(VerticalAlign.Center)

            if (!this.immersiveReaderActive && this.hasLotteryReplyCostHint()) {
              Row({ space: 4 }) {
                LinDoIcon({ name: 'Trophy', sizeVp: 11.5, color: this.palette.brandGold })
                Text('抽奖帖 · 参与回帖请留意站点积分说明')
                  .fontSize(10.8)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
                  .maxLines(1)
              }
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .borderRadius(this.palette.isLightweight ? 0 : 999)
              .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#B814171F' : '#CCFFFFFF'))
              .border({ width: 0.5, color: withHexAlpha(this.palette.brandGold, '66') })
              .alignItems(VerticalAlign.Center)
            }
          }
          .alignItems(HorizontalAlign.End)
          .visibility((this.immersiveReaderActive || this.focusScrollAutoHide) && !this.immersiveChromeVisible ? Visibility.None : Visibility.Visible)
          .margin({ right: 12, bottom: this.controlsBottomVp() })
          .id('reader_action_group')
          .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
            this.measureReaderActions(newS);
          })
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.showImmersiveTypographySheet) {
        LindoImmersiveTypographySheet({
          palette: this.readerPalette(),
          readerFontFamily: this.readerFontFamily,
          readerFontStep: this.readerFontStep,
          readerWidthMode: this.readerWidthMode,
          readerPaperMode: this.readerPaperMode,
          onChangeFontFamily: (family: string) => {
            this.onChangeReaderFontFamily(family);
          },
          onChangeFontStep: (step: number) => {
            this.onChangeReaderFontStep(step);
          },
          onChangeWidthMode: (mode: string) => {
            this.onChangeReaderWidthMode(mode);
          },
          onChangePaperMode: (mode: string) => {
            this.onChangeReaderPaperMode(mode);
          },
          onDismiss: () => {
            this.showImmersiveTypographySheet = false;
          },
          onExitImmersive: () => {
            this.setImmersiveReaderActive(false);
          }
        })
      }

      if (this.showTopicExportSheet && this.detail !== null) {
        TopicExportSheet({
          palette: this.readerPalette(),
          detail: this.detail,
          opUsernameFallback: this.detail.opUsername,
          onDismiss: () => {
            this.showTopicExportSheet = false;
          },
          onExportFeedback: (msg: string) => {
            this.onToast(msg);
          }
        })
      }

      if (this.showFloorNavigator && this.detail !== null) {
        TopicVerticalGlassFloorRail({
          visible: this.showFloorNavigator,
          currentFloor: this.currentReadingFloor(),
          lastFloor: this.totalFloorCount(),
          topClearanceVp: this.topBarClearanceVp(),
          bottomClearanceVp: this.controlsBottomVp() + Math.max(48, this.measuredReaderActionsHeightVp) + 10,
          endMarginVp: 12,
          palette: this.readerPalette(),
          enableAnimations: this.enableAnimations,
          onDismiss: () => {
            this.showFloorNavigator = false;
          },
          onJump: (target: number, exact: boolean) => {
            this.dismissResumedBanner();
            const total: number = this.totalFloorCount();
            this.jumpToFloor(target, this.currentReadingFloor(), exact && target >= total);
          }
        })
      }

      if (this.showPmMembers && this.detail !== null && this.isPrivateMessage() && this.isLoggedIn) {
        this.pmMembersDialog()
      }
      if (this.showNotifDialog && this.detail !== null) {
        TopicNotificationLevelDialog({
          currentLevel: this.detail.notificationLevel,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onSelectLevel: async (lv: number) => {
            if (this.detail !== null) {
              const topicIdSnap: number = this.detail.id;
              const res: ApiResult<number> = await DiscourseClient.setTopicNotificationLevel(topicIdSnap, lv);
              if (this.disposed || this.detail === null || this.detail.id !== topicIdSnap) {
                return;
              }
              if (res.ok && res.data !== null) {
                const nextLevel: number = res.data;
                const updated: TopicDetail = this.detail.cloneWithPosts(this.detail.posts);
                updated.notificationLevel = nextLevel;
                this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => {
                  const nextAll: TopicDetail = all.cloneWithPosts(all.posts);
                  nextAll.notificationLevel = nextLevel;
                  return nextAll;
                });
                this.onToast('已更新订阅级别');
              } else if (res.challengeRequired) {
                this.onTriggerVerify();
              } else {
                this.onToast(res.errorMessage);
              }
            }
          },
          onDismiss: () => {
            this.showNotifDialog = false;
          }
        })
      }

      if (this.confirmUnbookmarkTopic && this.detail !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#73000000')
            .onClick(() => {
              this.confirmUnbookmarkTopic = false;
            })
          Column({ space: 14 }) {
            Text('移除收藏？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('将把本话题从你的个人书签中移除。')
              .fontSize(13.5)
              .fontColor(this.palette.inkSecondary)
            Row({ space: 10 }) {
              Button('取消')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.confirmUnbookmarkTopic = false;
                })
              Button('确认移除')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor('#FFFFFF')
                .backgroundColor('#EF4444')
                .onClick(() => {
                  this.confirmUnbookmarkTopic = false;
                  this.toggleTopicBookmark();
                })
            }
            .width('100%')
          }
          .width('82%')
          .constraintSize({ maxWidth: 320 })
          .padding(18)
          .borderRadius(16)
          .backgroundColor(this.palette.cardSurface)
          .transition(this.modalCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.modalScrimTransition())
      }

      if (this.pendingDeletePost !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#73000000')
            .onClick(() => {
              if (!this.deletePostBusy) {
                this.pendingDeletePost = null;
              }
            })
          Column({ space: 14 }) {
            Text('删除回复？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('要删除第 ' + this.pendingDeletePost.postNumber.toString() + ' 楼的回复吗？此操作无法撤销。')
              .fontSize(13.5)
              .fontColor(this.palette.inkSecondary)
            Row({ space: 10 }) {
              Button('取消')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .enabled(!this.deletePostBusy)
                .onClick(() => {
                  this.pendingDeletePost = null;
                })
              Button(this.deletePostBusy ? '删除中…' : '确认删除')
                .type(ButtonType.Normal)
                .layoutWeight(1)
                .height(40)
                .borderRadius(10)
                .fontColor('#FFFFFF')
                .backgroundColor('#EF4444')
                .enabled(!this.deletePostBusy)
                .onClick(() => {
                  this.confirmDeletePost();
                })
            }
            .width('100%')
          }
          .width('82%')
          .constraintSize({ maxWidth: 320 })
          .padding(18)
          .borderRadius(16)
          .backgroundColor(this.palette.cardSurface)
          .transition(this.modalCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.modalScrimTransition())
      }

      if (this.showTocDialog && this.detail !== null) {
        TopicTocDialog({
          headings: this.topicTocHeadings(),
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onSelectHeading: (entry: TocHeadingEntry) => {
            this.jumpToFloor(entry.postNumber, this.currentReadingFloor());
            this.onToast('定位至：' + entry.title);
          },
          onDismiss: () => {
            this.showTocDialog = false;
          }
        })
      }

      if (this.inspectedBadge !== null) {
        BadgeDetailBottomSheet({
          badge: this.inspectedBadge,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          canSetAsTitle: false,
          onDismiss: () => {
            this.inspectedBadge = null;
          }
        })
      }

      if (this.revisionsPost !== null) {
        PostRevisionsDialog({
          postId: this.revisionsPost.id,
          initialVersion: this.revisionsPost.version,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onInspectUser: (u: string) => {
            this.revisionsPost = null;
            this.onInspectUser(u);
          },
          onDismiss: () => {
            this.revisionsPost = null;
          }
        })
      }

      if (this.reactionUsersPost !== null) {
        ReactionUsersDialog({
          postId: this.reactionUsersPost.id,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onInspectUser: (u: string) => {
            this.reactionUsersPost = null;
            this.onInspectUser(u);
          },
          onDismiss: () => {
            this.reactionUsersPost = null;
          }
        })
      }

      if (this.bookmarkEditorTarget !== null) {
        BookmarkEditorDialog({
          target: this.bookmarkEditorTarget,
          accountUsername: this.currentUsername,
          knownBookmarkNames: this.knownBookmarkNamesForEditor(),
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onSaved: (bid: number, savedName: string, savedReminderIso: string) => {
            if (!this.disposed && this.detail !== null && this.bookmarkEditorTarget !== null) {
              const targetSnap: BookmarkEditorTarget = this.bookmarkEditorTarget;
              const active: boolean = bid > 0;
              const isTopicLvl: boolean = targetSnap.isTopicLevel || targetSnap.postNumber <= 1;
              const applyBookmark = (srcPosts: PostItem[]): PostItem[] => srcPosts.map((p: PostItem) => {
                const matches: boolean =
                  (targetSnap.bookmarkableType === 'Post' && p.id === targetSnap.bookmarkableId) ||
                  (isTopicLvl && p.postNumber === 1);
                if (matches) {
                  const cp: PostItem = p.cloneUpdated();
                  cp.bookmarked = active;
                  cp.bookmarkId = active ? bid : 0;
                  cp.bookmarkName = active ? savedName : '';
                  cp.bookmarkReminderAtIso = active ? savedReminderIso : '';
                  return cp;
                }
                return p;
              });
              const updated: TopicDetail = this.detail.cloneWithPosts(applyBookmark(this.detail.posts));
              if (isTopicLvl) {
                updated.bookmarked = active;
                updated.bookmarkId = active ? bid : 0;
                updated.bookmarkName = active ? savedName : '';
                updated.bookmarkReminderAtIso = active ? savedReminderIso : '';
              }
              this.emitDetailMutation(updated, (all: TopicDetail): TopicDetail => {
                const nextAll: TopicDetail = all.cloneWithPosts(applyBookmark(all.posts));
                if (isTopicLvl) {
                  nextAll.bookmarked = active;
                  nextAll.bookmarkId = active ? bid : 0;
                  nextAll.bookmarkName = active ? savedName : '';
                  nextAll.bookmarkReminderAtIso = active ? savedReminderIso : '';
                }
                return nextAll;
              });
            }
          },
          onChallengeRequired: () => {
            this.bookmarkEditorTarget = null;
            this.onTriggerVerify();
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          },
          onDismiss: () => {
            this.bookmarkEditorTarget = null;
          }
        })
      }

      if (this.flagPost !== null) {
        FlagPostDialog({
          postId: this.flagPost.id,
          postNumber: this.flagPost.postNumber,
          authorUsername: this.flagPost.username,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onChallengeRequired: () => {
            this.flagPost = null;
            this.onTriggerVerify();
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          },
          onDismiss: () => {
            this.flagPost = null;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      this.renderDetailMain()
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private topicHeaderCard() {
    if (this.detail !== null) {
      Column({ space: 10 }) {
        TopicTitleText({
          title: this.detail.title,
          fancyTitle: this.detail.fancyTitle,
          fontSizeVp: 19.5 * this.fontScale,
          fontWeightVal: FontWeight.Bold,
          lineHeightVp: 27 * this.fontScale,
          fontColorVal: this.readerPalette().inkPrimary,
          maxLinesVal: 0,
          allowCopy: true
        })

        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.detail.categoryName.length > 0) {
            Row({ space: 4 }) {
              LinDoIcon({
                name: resolveOfficialCategoryVisual(this.detail.categoryName, this.detail.slug, this.detail.categoryColorHex).iconName,
                sizeVp: 12.5,
                color: resolveOfficialCategoryVisual(this.detail.categoryName, this.detail.slug, this.detail.categoryColorHex).colorHex
              })
              Text(this.detail.categoryName)
                .fontSize(12.5 * this.fontScale)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
            }
            .padding({ right: 12, top: 3, bottom: 3 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              if (this.detail !== null) {
                this.onSelectCategoryName(this.detail.categoryName);
              }
            })
          }

          ForEach(this.detail.tags, (tag: string) => {
            ReaderHeaderTagChip({
              rawTag: tag,
              fontScale: this.fontScale,
              palette: this.palette,
              onSelectTag: (selectedTag: string) => {
                this.onSelectTag(selectedTag);
              }
            })
          }, (tag: string) => 'hdtag_' + tag)

          if (this.detail.acceptedAnswerPostNumber > 0) {
            Row({ space: 5 }) {
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Check', sizeVp: 8, color: '#FFFFFF' })
              }
              .width(12)
              .height(12)
              .borderRadius(6)
              .backgroundColor('#10B981')
              Text('已解答 · #' + this.detail.acceptedAnswerPostNumber.toString() + ' ↓')
                .fontSize(12 * this.fontScale)
                .fontWeight(600)
                .fontColor(this.palette.isDark ? '#34D399' : '#059669')
            }
            .padding({ left: 7, right: 8, top: 3, bottom: 3 })
            .borderRadius(10)
            .backgroundColor(this.palette.isDark ? '#1A10B981' : '#1410B981')
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              if (this.detail !== null) {
                this.jumpToFloor(this.detail.acceptedAnswerPostNumber, 1);
              }
            })
          }
        }
        .width('100%')

        Row({ space: 8 }) {
          Text(formatCompactNumber(this.detail.views) + ' 次浏览 · ' + Math.max(0, this.detail.postsCount - 1).toString() + ' 条回复')
            .fontSize(12.2)
            .fontColor(this.palette.inkTertiary)
            .layoutWeight(1)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'Sparkles',
              sizeVp: 17,
              color: this.aiSummaryVisible ? this.palette.brandGold : this.palette.inkSecondary
            })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            this.toggleAiSummary();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.aiSummaryVisible) {
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              LinDoIcon({ name: 'Sparkles', sizeVp: 14, color: this.palette.brandGold })
              Text(this.aiSummaryRemote ? 'AI 总结' : '话题摘要')
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              if (this.aiSummaryLoading) {
                LinDoWaveDots({
                  colorHex: this.palette.inkSecondary,
                  dotSizeVp: 3,
                  enableAnimations: this.enableAnimations
                })
                Text('生成中…')
                  .fontSize(11)
                  .fontColor(this.palette.inkTertiary)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(this.aiSummaryText.length > 0 ? this.aiSummaryText : this.summarizeLocallySmart())
              .fontSize(13.5 * this.fontScale)
              .fontColor(this.palette.inkBody)
              .lineHeight(20 * this.fontScale)
              .copyOption(CopyOptions.LocalDevice)
          }
          .width('100%')
          .padding(12)
          .borderRadius(10)
          .backgroundColor(this.palette.cardSurface)
          .border({ width: 0.6, color: this.palette.hairline })
          .alignItems(HorizontalAlign.Start)
          .transition(this.stripTransition())
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .backgroundColor(this.readerPalette().cardSurface)
      .alignItems(HorizontalAlign.Start)
      .border({ width: { bottom: 0.5 }, color: this.readerPalette().hairline })
    }
  }

  @Builder
  private firstPostFilterStrip() {
    if (this.detail !== null) {
      if (this.totalFloorCount() <= 1 && this.filterMode === 'all') {
        Divider().color(this.readerPalette().hairline).strokeWidth(0.5)
      } else {
        Row({ space: 6 }) {
          Text(
            this.filterSwitching
              ? '切换中…'
              : (this.filterMode === 'summary'
                ? '热门精选 · ' + Math.max(0, this.detail.posts.length - 1).toString() + ' 条'
                : (this.filterMode === 'only_op'
                  ? '楼主发言 · ' + Math.max(this.detail.posts.length, this.detail.streamIds.length).toString() + ' 条'
                  : (this.filterMode === 'only_me'
                    ? '我的发言 · ' + Math.max(0, Math.max(this.detail.posts.length, this.detail.streamIds.length) - (this.detail.posts.length > 0 && this.detail.posts[0].postNumber === 1 && this.detail.posts[0].username.trim().toLowerCase() !== this.currentUsername.trim().toLowerCase() ? 1 : 0)).toString() + ' 条'
                    : Math.max(0, this.detail.postsCount - 1).toString() + ' 条回复')))
          )
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.readerPalette().inkSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.filterSwitching) {
            LinDoWaveDots({
              colorHex: this.readerPalette().inkSecondary,
              dotSizeVp: 3.5,
              enableAnimations: this.enableAnimations
            })
          }

          Row({ space: 2 }) {
            Text('全部')
              .fontSize(11.5)
              .fontWeight(this.filterMode === 'all' ? 600 : FontWeight.Normal)
              .fontColor(this.filterMode === 'all' ? this.readerPalette().activeChipText : this.readerPalette().inkTertiary)
              .maxLines(1)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(6)
              .backgroundColor(this.filterMode === 'all' ? this.readerPalette().canvas : Color.Transparent)
              .onClick(() => {
                this.switchFilterMode('all');
              })

            if (this.detail.hasSummary) {
              Text('热门回复')
                .fontSize(11.5)
                .fontWeight(this.filterMode === 'summary' ? 600 : FontWeight.Normal)
                .fontColor(this.filterMode === 'summary' ? this.readerPalette().activeChipText : this.readerPalette().inkTertiary)
                .maxLines(1)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(6)
                .backgroundColor(this.filterMode === 'summary' ? this.readerPalette().canvas : Color.Transparent)
                .onClick(() => {
                  this.switchFilterMode('summary');
                })
            }

            Text('只看楼主')
              .fontSize(11.5)
              .fontWeight(this.filterMode === 'only_op' ? 600 : FontWeight.Normal)
              .fontColor(this.filterMode === 'only_op' ? this.readerPalette().activeChipText : this.readerPalette().inkTertiary)
              .maxLines(1)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(6)
              .backgroundColor(this.filterMode === 'only_op' ? this.readerPalette().canvas : Color.Transparent)
              .onClick(() => {
                this.switchFilterMode('only_op');
              })

            Text('只看自己')
              .fontSize(11.5)
              .fontWeight(this.filterMode === 'only_me' ? 600 : FontWeight.Normal)
              .fontColor(this.filterMode === 'only_me' ? this.readerPalette().activeChipText : this.readerPalette().inkTertiary)
              .maxLines(1)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(6)
              .backgroundColor(this.filterMode === 'only_me' ? this.readerPalette().canvas : Color.Transparent)
              .onClick(() => {
                this.switchFilterMode('only_me');
              })
          }
          .padding(2)
          .borderRadius(8)
          .backgroundColor(this.readerPalette().subtleSurface)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 9, bottom: 9 })
        .backgroundColor(this.readerPalette().cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.readerPalette().hairline })
        .alignItems(VerticalAlign.Center)
      }
    }
  }
}
