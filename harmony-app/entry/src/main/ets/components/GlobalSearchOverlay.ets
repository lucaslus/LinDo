import { GlassTitleBar } from '../ui/GlassTitleBar';
import { inputMethod } from '@kit.IMEKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  CategoryMeta,
  PostItem,
  formatRelativeTime,
  SearchHitItem,
  SearchTagItem,
  TopicDetail,
  TopicUser
} from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient, GlobalSearchBundle } from '../core/network/DiscourseClient';
import { postPreviewText } from '../core/render/PostPreviewText';
import { LinuxDoInternalRoute, LinuxDoSiteRules, SearchDirectTopicTarget } from '../core/site/LinuxDoSiteRules';
import { SessionStore } from '../core/storage/SessionStore';
import {
  CategoryVisualSpec,
  DEFAULT_LIGHT_PALETTE,
  HIDE_AVATARS_ENABLED_KEY,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from './LinDoIcon';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import {
  LinearPulseLoadingFooter,
  LinDoEmptyState,
  LinDoLoadFailure,
  LinDoLoadingIndicator,
  LinDoStatusNotice
} from '../ui/LinDoMascot';
import { TypographyScalePolicy } from '../ui/TypographyScalePolicy';

class SearchSortTab {
  key: string;
  label: string;
  orderSuffix: string;

  constructor(key: string, label: string, orderSuffix: string) {
    this.key = key;
    this.label = label;
    this.orderSuffix = orderSuffix;
  }
}

class KeywordPairRow {
  left: string;
  right: string;

  constructor(left: string, right: string) {
    this.left = left;
    this.right = right;
  }
}

const SEARCH_SORTS: SearchSortTab[] = [
  new SearchSortTab('relevance', '相关性', ''),
  new SearchSortTab('latest', '最新发帖', ' order:latest'),
  new SearchSortTab('latest_topic', '最新话题', ' order:latest_topic'),
  new SearchSortTab('likes', '最多获赞', ' order:likes'),
  new SearchSortTab('views', '最多浏览', ' order:views'),
  new SearchSortTab('read', '最近阅读', ' order:read')
];

const HOT_SEARCH_KEYWORD_ROWS: KeywordPairRow[] = [
  new KeywordPairRow('Claude', 'DeepSeek'),
  new KeywordPairRow('MCP', '人工智能'),
  new KeywordPairRow('Cursor', '开源项目'),
  new KeywordPairRow('Docker', '快问快答')
];

type TimeWindowFilter = '' | '7d' | '30d' | '1y';

class DirectLinkTopicPreview {
  topicId: number = 0;
  postNumber: number = 1;
  title: string = '';
  authorUsername: string = '';
  authorAvatarTemplate: string = '';
  categoryName: string = '';
  excerpt: string = '';
  postsCount: number = 0;
  likeCount: number = 0;
}

class SearchDirectLinkPreviewCache {
  private static readonly MAX_ENTRIES: number = 48;
  private static readonly cache: Map<string, DirectLinkTopicPreview> = new Map<string, DirectLinkTopicPreview>();

  static get(key: string): DirectLinkTopicPreview | null {
    const hit: DirectLinkTopicPreview | undefined = SearchDirectLinkPreviewCache.cache.get(key);
    if (hit === undefined) {
      return null;
    }
    SearchDirectLinkPreviewCache.cache.delete(key);
    SearchDirectLinkPreviewCache.cache.set(key, hit);
    return hit;
  }

  static put(key: string, value: DirectLinkTopicPreview): void {
    if (SearchDirectLinkPreviewCache.cache.has(key)) {
      SearchDirectLinkPreviewCache.cache.delete(key);
    }
    SearchDirectLinkPreviewCache.cache.set(key, value);
    if (SearchDirectLinkPreviewCache.cache.size > SearchDirectLinkPreviewCache.MAX_ENTRIES) {
      const oldest: string | undefined = SearchDirectLinkPreviewCache.cache.keys().next().value;
      if (oldest !== undefined) {
        SearchDirectLinkPreviewCache.cache.delete(oldest);
      }
    }
  }
}

@Component
struct SearchFilterChip {
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(11.8)
      .fontWeight(this.active ? 600 : FontWeight.Normal)
      .fontColor(this.active ? this.palette.activeChipText : this.palette.inkSecondary)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(14)
      .backgroundColor(this.active ? this.palette.activeChipBg : this.palette.subtleSurface)
      .onClick(() => {
        this.onTap();
      })
  }
}

@Component
struct SearchHotKeywordCell {
  @Prop keyword: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};

  private visual(): TagVisualSpec {
    return resolveOfficialTagVisual(this.keyword);
  }

  private iconColor(): string {
    const v: TagVisualSpec = this.visual();
    if (!v.isFallback && v.colorHex.length > 0) {
      return v.colorHex;
    }
    return this.palette.inkTertiary;
  }

  build() {
    Row({ space: 8 }) {
      LinDoIcon({
        name: this.visual().iconName,
        sizeVp: this.visual().isFallback ? 12 : 13.5,
        color: this.iconColor()
      })
      Text(this.keyword)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(10)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.Transparent)
    .stateStyles({
      normal: {
        .opacity(1.0)
      },
      pressed: {
        .opacity(0.62)
      }
    })
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 1:1 复刻 Android `GlobalSearchModalSheet`：
 * - 账号维度 `RecentSearches`（最多 20 条，单行列表与单条删除/一键清空）+ 官方图标双列热门搜索关键词；
 * - 严格按 `buildAdvancedSearchQuery` 拼装高级查询语法（无自动键入刷请求、支持回车/搜索提交、草稿变更提示）；
 * - 支持多页滚动分页与分页失败底部重试、用户/标签实体命中胶囊、命中卡片本地即时降暗、无尾随点元信息与总结果数收尾。
 */
@Component
export struct GlobalSearchOverlay {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop categories: CategoryMeta[] = [];
  @Prop initialQuery: string = '';
  @Prop @Watch('onSearchQuerySeqChanged') searchQuerySeq: number = 0;
  @Prop @Watch('onVerifyRetrySignalChanged') verifyRetrySignal: number = 0;
  @Prop @Watch('onOwnerChanged') currentUsername: string = '';
  @Prop isLoggedIn: boolean = true;
  @Prop visitedTopicIds: number[] = [];
  @Prop enableAnimations: boolean = true;
  @Prop echRoutingMode: string = 'ech_force_direct';

  onClose: () => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onSwitchNetworkModeAndRetry: (nextMode: string) => void = () => {};
  onSelectTag: ((tag: string) => void) | null = null;

  @State @Watch('updateDirectLink') private queryText: string = '';
  @State private directRoute: LinuxDoInternalRoute | null = null;
  @State private directRouteExplicit: boolean = false;
  @State private directPreview: DirectLinkTopicPreview | null = null;
  @State private resolvingPost: boolean = false;
  private linkRequest: number = 0;
  private directPreviewReqSeq: number = 0;
  private directPreviewTimerId: number = -1;
  @State private committedQuery: string = '';
  @State private committedComposedQuery: string = '';
  @State private recentSearches: string[] = [];
  @State private inputComposing: boolean = false;
  @State private userScope: boolean = false;
  @State private sortKey: string = 'relevance';
  @State private inTitleOnly: boolean = false;
  @State private solvedOnly: boolean = false;
  @State private timeWindow: TimeWindowFilter = '';
  @State private showMoreFilters: boolean = false;
  @State private selectedCategorySlug: string = '';
  @State private tagFilterText: string = '';
  @State private authorFilterText: string = '';
  @State private authorSuggestions: TopicUser[] = [];
  private authorSuggestTimerId: number = -1;
  private authorSuggestSeq: number = 0;
  private focusTimerId: number = -1;

  @State private loading: boolean = false;
  @State private loadingMore: boolean = false;
  @State private loadMoreError: boolean = false;
  @State private loadMoreChallenge: boolean = false;
  @State private searchPage: number = 1;
  @State private hasMorePosts: boolean = false;
  @State private hasSearched: boolean = false;
  @State private errorMessage: string = '';
  @State private challengeRequired: boolean = false;
  @State private authRequired: boolean = false;
  @State private permissionDenied: boolean = false;
  @State private users: TopicUser[] = [];
  @State private tagItems: SearchTagItem[] = [];
  @State private hits: SearchHitItem[] = [];
  @State private openedResultKeys: string[] = [];

  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @StorageProp(HIDE_AVATARS_ENABLED_KEY) private hideAvatars: boolean = false;

  private searchReqSeq: number = 0;
  private lastConsumedVerifySignal: number = 0;

  aboutToAppear(): void {
    this.recentSearches = SessionStore.loadSearchHistory(this.currentUsername);
    if (this.initialQuery.trim().length > 0) {
      this.queryText = this.initialQuery.trim();
      this.executeSearch(true);
    } else if (!this.hasSearched && this.queryText.trim().length === 0) {
      this.focusTimerId = setTimeout(() => {
        this.focusTimerId = -1;
        try {
          this.getUIContext().getFocusController().requestFocus('global_search_input');
        } catch (_err) {
          // ignore
        }
      }, 120);
    }
  }

  aboutToDisappear(): void {
    this.linkRequest += 1;
    this.directPreviewReqSeq += 1;
    this.authorSuggestSeq += 1;
    this.clearDirectPreviewTimer();
    this.clearAuthorSuggestTimer();
    if (this.focusTimerId >= 0) {
      clearTimeout(this.focusTimerId);
      this.focusTimerId = -1;
    }
    this.searchReqSeq += 1;
    try {
      inputMethod.getController().stopInputSession().catch(() => {});
    } catch (_err) {
      // Ignore if no active IME session.
    }
  }

  private clearAuthorSuggestTimer(): void {
    if (this.authorSuggestTimerId >= 0) {
      clearTimeout(this.authorSuggestTimerId);
      this.authorSuggestTimerId = -1;
    }
  }

  private scheduleAuthorSuggestions(raw: string): void {
    this.clearAuthorSuggestTimer();
    const clean: string = raw.trim().replace(/^@+/, '').trim();
    if (clean.length === 0) {
      this.authorSuggestSeq += 1;
      this.authorSuggestions = [];
      return;
    }
    const seq: number = ++this.authorSuggestSeq;
    this.authorSuggestTimerId = setTimeout(() => {
      this.authorSuggestTimerId = -1;
      DiscourseClient.searchDirectoryUsers(clean, 1).then((res: ApiResult<GlobalSearchBundle>) => {
        if (seq !== this.authorSuggestSeq) {
          return;
        }
        if (res.ok && res.data !== null) {
          this.authorSuggestions = res.data.users.slice(0, 6);
        } else {
          this.authorSuggestions = [];
        }
      }).catch(() => {
        if (seq === this.authorSuggestSeq) {
          this.authorSuggestions = [];
        }
      });
    }, 260);
  }

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
      // Ignore if focus controller is unavailable.
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {});
    } catch (_err) {
      // Ignore if no active IME session.
    }
  }

  private effectiveBottomPad(): number {
    return this.keyboardHeightVp > 0 ? 12 : (28 + this.bottomAvoidVp);
  }

  private pressedRowBg(): string {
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
      .combine(TransitionEffect.translate({ y: -8 }));
  }

  private onSearchQuerySeqChanged(): void {
    const trimmed: string = this.initialQuery.trim();
    if (trimmed.length > 0) {
      this.userScope = false;
      this.queryText = trimmed;
      this.updateDirectLink();
      this.executeSearch(true);
    }
  }

  private onVerifyRetrySignalChanged(): void {
    if (this.verifyRetrySignal <= 0 || this.verifyRetrySignal === this.lastConsumedVerifySignal) {
      return;
    }
    this.lastConsumedVerifySignal = this.verifyRetrySignal;
    if (this.loading || this.loadingMore || !this.hasSearched) {
      return;
    }
    if (this.challengeRequired || (this.errorMessage.length > 0 && !this.isGuestAuthBlocked() && !this.permissionDenied)) {
      DiscourseClient.prepareForManualRecovery();
      this.executeSearch(true);
      return;
    }
    if (this.loadMoreChallenge || this.loadMoreError) {
      DiscourseClient.prepareForManualRecovery();
      this.executeSearch(false);
    }
  }

  private onOwnerChanged(): void {
    this.updateDirectLink();
    this.resetSearchResults();
    this.recentSearches = SessionStore.loadSearchHistory(this.currentUsername);
  }

  private hasAdvFields(): boolean {
    return this.selectedCategorySlug.trim().length > 0 ||
      this.tagFilterText.trim().length > 0 ||
      this.authorFilterText.trim().length > 0;
  }

  private formatDateDaysAgo(days: number): string {
    const dt: Date = new Date(Date.now() - days * 86400000);
    const y: string = dt.getFullYear().toString();
    const m: string = (dt.getMonth() + 1).toString().padStart(2, '0');
    const d: string = dt.getDate().toString().padStart(2, '0');
    return y + '-' + m + '-' + d;
  }

  private buildAdvancedCoreQuery(rawBase: string): string {
    const parts: string[] = [];
    const base: string = rawBase.trim();
    if (base.length > 0) {
      parts.push(base);
    }
    const cat: string = this.selectedCategorySlug.trim().replace(/^#/, '').trim();
    if (cat.length > 0) {
      parts.push('#' + cat);
    }
    const tag: string = this.tagFilterText.trim().replace(/^tags:/i, '').replace(/^#/, '').trim();
    if (tag.length > 0) {
      parts.push('tags:' + tag);
    }
    const author: string = this.authorFilterText.trim().replace(/^@/, '').trim();
    if (author.length > 0) {
      parts.push('@' + author);
    }
    if (this.inTitleOnly) {
      parts.push('in:title');
    }
    if (this.solvedOnly) {
      parts.push('status:solved');
    }
    if (this.timeWindow === '7d') {
      parts.push('after:' + this.formatDateDaysAgo(7));
    } else if (this.timeWindow === '30d') {
      parts.push('after:' + this.formatDateDaysAgo(30));
    } else if (this.timeWindow === '1y') {
      parts.push('after:' + this.formatDateDaysAgo(365));
    }
    return parts.join(' ').trim();
  }

  private switchScope(users: boolean): void {
    if (users === this.userScope || this.inputComposing) {
      return;
    }
    this.userScope = users;
    this.showMoreFilters = false;
    this.resetSearchResults();
    this.updateDirectLink();
    if (this.canSubmitSearch()) {
      this.executeSearch(true);
    }
  }

  private skipNextAuthorSuggestFor: string = '';
  private lastAvatarTapAtMs: number = 0;

  private searchPostsByAuthor(username: string): void {
    const clean: string = username.trim().replace(/^[@＠]+/, '').trim();
    if (clean.length === 0) {
      return;
    }
    this.dismissKeyboard();
    this.resetSearchResults();
    this.userScope = false;
    this.queryText = '';
    this.updateDirectLink();
    this.clearAuthorSuggestTimer();
    this.authorSuggestSeq += 1;
    this.skipNextAuthorSuggestFor = clean;
    this.authorFilterText = clean;
    this.authorSuggestions = [];
    this.showMoreFilters = true;
    this.executeSearch(true);
  }

  private buildComposedQuery(): string {
    if (this.userScope) {
      return this.queryText.trim().replace(/^[@＠]+/, '').trim();
    }
    const core: string = this.buildAdvancedCoreQuery(this.queryText);
    if (core.length === 0) {
      return '';
    }
    for (let i = 0; i < SEARCH_SORTS.length; i++) {
      if (SEARCH_SORTS[i].key === this.sortKey && SEARCH_SORTS[i].orderSuffix.length > 0) {
        return (core + SEARCH_SORTS[i].orderSuffix).trim();
      }
    }
    return core;
  }

  private canSubmitSearch(): boolean {
    return !this.inputComposing && !this.resolvingPost &&
      (this.directRouteExplicit || this.buildComposedQuery().length > 0);
  }

  private hasPendingDraftEdit(): boolean {
    if (!this.hasSearched || this.committedComposedQuery.length === 0) {
      return false;
    }
    const currentComposed: string = this.buildComposedQuery();
    return currentComposed.length > 0 && currentComposed !== this.committedComposedQuery;
  }

  private resetSearchResults(): void {
    this.searchReqSeq += 1;
    this.hasSearched = false;
    this.loading = false;
    this.loadingMore = false;
    this.loadMoreError = false;
    this.loadMoreChallenge = false;
    this.hasMorePosts = false;
    this.searchPage = 1;
    this.committedQuery = '';
    this.committedComposedQuery = '';
    this.errorMessage = '';
    this.challengeRequired = false;
    this.authRequired = false;
    this.permissionDenied = false;
    this.users = [];
    this.tagItems = [];
    this.hits = [];
    this.openedResultKeys = [];
  }

  private clearDirectPreviewTimer(): void {
    if (this.directPreviewTimerId >= 0) {
      clearTimeout(this.directPreviewTimerId);
      this.directPreviewTimerId = -1;
    }
  }

  private directPreviewCacheKey(route: LinuxDoInternalRoute): string {
    const scope: string = ArkWebApiBridge.shared().getSessionGen().toString() + ':' + this.currentUsername.trim().toLowerCase();
    if (route.kind === 'post') {
      return scope + '|p:' + route.postId.toString();
    }
    return scope + '|t:' + route.topicId.toString() + ':' + route.postNumber.toString();
  }

  private resolveCategoryNameById(catId: number): string {
    if (catId <= 0) {
      return '';
    }
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === catId) {
        return this.categories[i].name;
      }
      for (let j = 0; j < this.categories[i].subcategories.length; j++) {
        if (this.categories[i].subcategories[j].id === catId) {
          return this.categories[i].subcategories[j].name;
        }
      }
    }
    const cachedCat: CategoryMeta | undefined = DiscourseClient.getCategoryById(catId);
    return cachedCat !== undefined ? cachedCat.name : '';
  }

  private scheduleDirectLinkPreview(route: LinuxDoInternalRoute): void {
    this.clearDirectPreviewTimer();
    const cacheKey: string = this.directPreviewCacheKey(route);
    const cached: DirectLinkTopicPreview | null = SearchDirectLinkPreviewCache.get(cacheKey);
    if (cached !== null) {
      this.directPreview = cached;
      return;
    }
    this.directPreview = null;
    const seq: number = ++this.directPreviewReqSeq;
    this.directPreviewTimerId = setTimeout(() => {
      this.directPreviewTimerId = -1;
      this.fetchDirectLinkPreviewSilently(route, cacheKey, seq);
    }, 260);
  }

  private async fetchDirectLinkPreviewSilently(
    route: LinuxDoInternalRoute,
    cacheKey: string,
    seq: number
  ): Promise<void> {
    if (seq !== this.directPreviewReqSeq || DiscourseClient.getServerRateLimitUntilMs() > Date.now()) {
      return;
    }
    try {
      let targetTopicId: number = route.topicId;
      let targetFloor: number = route.postNumber > 1 && route.postNumber < 999999 ? route.postNumber : 1;
      let preloadedPost: PostItem | null = null;
      if (route.kind === 'post' && route.postId > 0) {
        const postRes: ApiResult<PostItem> = await DiscourseClient.fetchPostById(route.postId, true);
        if (seq !== this.directPreviewReqSeq || !postRes.ok || postRes.data === null || postRes.data.topicId <= 0) {
          return;
        }
        preloadedPost = postRes.data;
        targetTopicId = postRes.data.topicId;
        targetFloor = Math.max(1, postRes.data.postNumber);
      }
      if (targetTopicId <= 0) {
        return;
      }
      const detailRes: ApiResult<TopicDetail> = await DiscourseClient.fetchTopicDetail(
        targetTopicId,
        targetFloor,
        '',
        false,
        false,
        true
      );
      if (seq !== this.directPreviewReqSeq || !detailRes.ok || detailRes.data === null) {
        return;
      }
      const detail: TopicDetail = detailRes.data;
      let chosenPost: PostItem | null = preloadedPost;
      if (chosenPost === null && detail.posts.length > 0) {
        if (route.postNumber === 999999) {
          chosenPost = detail.posts[detail.posts.length - 1];
        } else {
          for (let i = 0; i < detail.posts.length; i++) {
            if (detail.posts[i].postNumber === targetFloor) {
              chosenPost = detail.posts[i];
              break;
            }
          }
          if (chosenPost === null) {
            chosenPost = detail.posts[0];
          }
        }
      }
      const pv: DirectLinkTopicPreview = new DirectLinkTopicPreview();
      pv.topicId = detail.id > 0 ? detail.id : targetTopicId;
      pv.postNumber = chosenPost !== null ? Math.max(1, chosenPost.postNumber) : targetFloor;
      pv.title = detail.title.trim();
      pv.authorUsername = chosenPost !== null ? chosenPost.username : '';
      pv.authorAvatarTemplate = chosenPost !== null ? chosenPost.avatarTemplate : '';
      pv.categoryName = detail.categoryName.trim().length > 0
        ? detail.categoryName.trim()
        : this.resolveCategoryNameById(detail.categoryId);
      pv.excerpt = chosenPost !== null ? postPreviewText(chosenPost.cookedHtml, 120) : '';
      pv.postsCount = detail.postsCount;
      pv.likeCount = chosenPost !== null ? chosenPost.likeCount : 0;
      if (pv.title.length > 0) {
        SearchDirectLinkPreviewCache.put(cacheKey, pv);
        if (seq === this.directPreviewReqSeq) {
          this.directPreview = pv;
        }
      }
    } catch (_err) {
      // Silent fallback on background preview failures.
    }
  }

  private updateDirectLink(): void {
    this.linkRequest += 1;
    this.directPreviewReqSeq += 1;
    this.clearDirectPreviewTimer();
    this.resolvingPost = false;
    const nextTarget: SearchDirectTopicTarget | null = this.userScope || this.inputComposing
      ? null
      : LinuxDoSiteRules.searchDirectTopicTarget(this.queryText);
    const nextRoute: LinuxDoInternalRoute | null = nextTarget !== null ? nextTarget.route : null;
    this.directRoute = nextRoute;
    this.directRouteExplicit = nextTarget !== null && nextTarget.isExplicit;
    if (nextRoute !== null) {
      this.scheduleDirectLinkPreview(nextRoute);
    } else {
      this.directPreview = null;
    }
  }

  private directLabel(): string {
    const route: LinuxDoInternalRoute | null = this.directRoute;
    if (route === null) {
      return '';
    }
    if (route.kind === 'post') {
      return '直达楼层短链 #' + route.postId.toString();
    }
    return '直达帖子 #' + route.topicId.toString() + (route.postNumber === 999999 ? ' · 末楼' :
      (route.postNumber > 1 ? ' · 第 ' + route.postNumber.toString() + ' 楼' : ''));
  }

  private async openDirectLink(route: LinuxDoInternalRoute): Promise<void> {
    if (this.resolvingPost) {
      return;
    }
    this.dismissKeyboard();
    this.resetSearchResults();
    if (route.kind === 'topic') {
      this.onOpenTopicFloor(route.topicId, route.postNumber);
      return;
    }
    const seq: number = ++this.linkRequest;
    this.resolvingPost = true;
    try {
      // Explicit user tap on /p/<id> must run as foreground (background=false) so it wakes parked bridges and surfaces real errors
      const result: ApiResult<PostItem> = await DiscourseClient.fetchPostById(route.postId, false);
      if (seq !== this.linkRequest) {
        return;
      }
      if (result.ok && result.data !== null && result.data.topicId > 0) {
        this.resolvingPost = false;
        this.onOpenTopicFloor(result.data.topicId, Math.max(1, result.data.postNumber));
        return;
      }
      this.resolvingPost = false;
      this.hasSearched = true;
      this.challengeRequired = result.challengeRequired;
      this.errorMessage = result.errorMessage.trim().length > 0
        ? result.errorMessage.trim()
        : '暂时无法解析楼层，请稍后重试';
      return;
    } catch (_err) {
      // Fall through to generic fallback below.
    }
    if (seq === this.linkRequest) {
      this.resolvingPost = false;
      this.hasSearched = true;
      this.errorMessage = '暂时无法解析楼层，请稍后重试';
    }
  }

  private async executeSearch(reset: boolean = true): Promise<void> {
    if (this.inputComposing) {
      return;
    }
    const target: SearchDirectTopicTarget | null = this.userScope ? null : LinuxDoSiteRules.searchDirectTopicTarget(this.queryText);
    if (reset && target !== null && target.isExplicit) {
      await this.openDirectLink(target.route);
      return;
    }
    const composed: string = this.buildComposedQuery();
    if (composed.length === 0) {
      this.resetSearchResults();
      return;
    }
    let reqSeq: number = this.searchReqSeq;
    if (reset) {
      reqSeq = ++this.searchReqSeq;
      this.searchPage = 1;
      this.hasMorePosts = false;
      this.loading = true;
      this.loadingMore = false;
      this.loadMoreError = false;
      this.loadMoreChallenge = false;
      this.hasSearched = true;
      this.errorMessage = '';
      this.challengeRequired = false;
      this.authRequired = false;
      this.permissionDenied = false;
      this.committedQuery = this.queryText.trim();
      this.committedComposedQuery = composed;
      this.openedResultKeys = [];
      if (this.committedQuery.length > 0) {
        this.recentSearches = SessionStore.recordSearchQuery(this.currentUsername, this.committedQuery);
      }
    } else {
      if (this.loading || this.loadingMore || !this.hasMorePosts || this.hasPendingDraftEdit()) {
        return;
      }
      this.loadingMore = true;
      this.loadMoreError = false;
      this.loadMoreChallenge = false;
    }

    const targetPage: number = reset ? 1 : (this.searchPage + 1);
    const res: ApiResult<GlobalSearchBundle> = this.userScope
      ? await DiscourseClient.searchDirectoryUsers(composed, 20, true)
      : await DiscourseClient.searchFullSite(composed, targetPage);
    if (reqSeq !== this.searchReqSeq) {
      return;
    }
    if (reset) {
      this.loading = false;
    } else {
      this.loadingMore = false;
    }

    if (!res.ok || res.data === null) {
      if (reset) {
        this.errorMessage = res.errorMessage.length > 0 ? res.errorMessage : '搜索失败，请重试';
        this.challengeRequired = res.challengeRequired;
        this.authRequired = res.authRequired || (!this.isLoggedIn && (res.status === 401 || res.status === 403));
        this.permissionDenied = !this.authRequired && !res.challengeRequired && res.status === 403;
      } else {
        this.loadMoreError = true;
        this.loadMoreChallenge = res.challengeRequired;
      }
      return;
    }

    if (reset) {
      this.users = res.data.users.slice(0, this.userScope ? 20 : 6);
      this.tagItems = res.data.tagItems.slice(0, 8);
      const deduped: SearchHitItem[] = [];
      const seenPage1: Set<string> = new Set<string>();
      for (let i = 0; i < res.data.hits.length; i++) {
        const h: SearchHitItem = res.data.hits[i];
        const k: string = h.topicId.toString() + '_' + h.postNumber.toString();
        if (!seenPage1.has(k)) {
          seenPage1.add(k);
          deduped.push(h);
        }
      }
      this.hits = deduped;
      this.searchPage = 1;
      this.hasMorePosts = res.data.hasMorePosts;
    } else {
      const merged: SearchHitItem[] = this.hits.slice();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < merged.length; i++) {
        seen.add(merged[i].topicId.toString() + '_' + merged[i].postNumber.toString());
      }
      let addedCount: number = 0;
      for (let i = 0; i < res.data.hits.length; i++) {
        const h: SearchHitItem = res.data.hits[i];
        const k: string = h.topicId.toString() + '_' + h.postNumber.toString();
        if (!seen.has(k)) {
          seen.add(k);
          merged.push(h);
          addedCount += 1;
        }
      }
      if (addedCount === 0) {
        this.hasMorePosts = false;
      } else {
        this.hits = merged;
        this.searchPage = targetPage;
        this.hasMorePosts = res.data.hasMorePosts;
      }
    }
  }

  private handleScrollIndex(endIdx: number): void {
    if (
      this.hasMorePosts &&
      !this.loading &&
      !this.loadingMore &&
      !this.loadMoreError &&
      !this.hasPendingDraftEdit() &&
      this.hits.length > 0 &&
      endIdx >= this.hits.length - 4
    ) {
      this.executeSearch(false);
    }
  }

  private clearAdvFields(): void {
    this.selectedCategorySlug = '';
    this.tagFilterText = '';
    this.authorFilterText = '';
    if (this.hasSearched && this.canSubmitSearch()) {
      this.executeSearch(true);
    }
  }

  private findCategoryById(catId: number): CategoryMeta | null {
    if (catId <= 0) {
      return null;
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
    const cached: CategoryMeta | undefined = DiscourseClient.getCategoryById(catId);
    return cached !== undefined ? cached : null;
  }

  private hasCategoryForId(catId: number): boolean {
    return this.findCategoryById(catId) !== null;
  }

  private categoryNameForId(catId: number): string {
    const found: CategoryMeta | null = this.findCategoryById(catId);
    if (found === null || found.name.trim().length === 0) {
      return '';
    }
    return found.name.replace(/[,，]\s*/g, ' · ').trim();
  }

  private isCategoryRestrictedForId(catId: number): boolean {
    const found: CategoryMeta | null = this.findCategoryById(catId);
    return found !== null && found.readRestricted;
  }

  private categoryVisualForId(catId: number): CategoryVisualSpec {
    const found: CategoryMeta | null = this.findCategoryById(catId);
    if (found !== null) {
      return resolveOfficialCategoryVisual(found.name, found.slug, found.colorHex);
    }
    return resolveOfficialCategoryVisual('', '', '0088CC');
  }

  private topCategoryQuickChips(): CategoryMeta[] {
    const out: CategoryMeta[] = [];
    for (let i = 0; i < this.categories.length && out.length < 6; i++) {
      if (this.categories[i].slug.trim().length > 0) {
        out.push(this.categories[i]);
      }
    }
    return out;
  }

  private isLastHit(idx: number): boolean {
    return idx >= this.hits.length - 1;
  }

  private hitResultKey(hit: SearchHitItem): string {
    return hit.topicId.toString() + '_' + hit.postNumber.toString();
  }

  private isHitOpened(hit: SearchHitItem): boolean {
    return hit.visited ||
      this.visitedTopicIds.indexOf(hit.topicId) >= 0 ||
      this.openedResultKeys.indexOf(this.hitResultKey(hit)) >= 0;
  }

  private markHitOpened(hit: SearchHitItem): void {
    const key: string = this.hitResultKey(hit);
    if (this.openedResultKeys.indexOf(key) < 0) {
      const next: string[] = this.openedResultKeys.slice();
      next.push(key);
      this.openedResultKeys = next;
    }
  }

  private formatHitMeta(hit: SearchHitItem): string {
    const parts: string[] = [];
    if (hit.postNumber > 1) {
      parts.push('#' + hit.postNumber.toString());
    }
    const rel: string = formatRelativeTime(hit.createdAtIso);
    if (rel.length > 0) {
      parts.push(rel);
    }
    if (parts.length === 0) {
      return '';
    }
    return ' · ' + parts.join(' · ');
  }

  private isGuestAuthBlocked(): boolean {
    if (this.isLoggedIn) {
      return false;
    }
    return this.authRequired ||
      this.errorMessage.includes('登录') ||
      this.errorMessage.includes('权限') ||
      this.errorMessage.includes('403');
  }

  private errorNoticeIconName(): string {
    if (this.isGuestAuthBlocked() || this.permissionDenied) {
      return 'FaLock';
    }
    return this.challengeRequired ? 'ShieldCheck' : 'InfoCircle';
  }

  private readingScale(): number {
    return TypographyScalePolicy.tiered(this.fontScale).reading;
  }

  private searchEndDoneText(): string {
    return '没有更多了 · 共找到 ' + this.hits.length.toString() + ' 条相关结果';
  }

  private frostedHeaderBg(): string {
    return this.palette.isLightweight ? this.palette.cardSurface : withHexAlpha(this.palette.cardSurface, this.palette.isDark ? 'CC' : 'D4');
  }

  @Builder
  private scopeOption(users: boolean) {
    Text(users ? '用户' : '综合')
      .id(users ? 'search_scope_users' : 'search_scope_all')
      .fontSize(11.8).fontWeight(this.userScope === users ? 600 : 500)
      .fontColor(this.userScope === users ? this.palette.activeChipText : this.palette.inkSecondary)
      .padding({ left: 10, right: 10, top: 3, bottom: 3 }).borderRadius(12)
      .backgroundColor(this.userScope === users ? this.palette.activeChipBg : Color.Transparent)
      .responseRegion({ x: 0, y: -8, width: '100%', height: 38 })
      .onClick(() => { this.switchScope(users); })
  }

  @Builder
  private directoryCard(u: TopicUser) {
    Column() {
      Row({ space: 12 }) {
        SmartAvatar({
          avatarTemplate: u.avatarTemplate, username: u.username, primaryGroupName: u.primaryGroupName,
          flairUrl: '', sizeVp: 38, palette: this.palette
        })
        Column() {
          Row({ space: 6 }) {
            Text(u.name.trim().length > 0 && u.name !== u.username ? u.name : '@' + u.username)
              .fontSize(14.2).fontWeight(600).fontColor(this.palette.inkPrimary)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
            if (u.trustLevel >= 0) {
              Text('Lv' + u.trustLevel.toString())
                .fontSize(10.5).fontColor(this.palette.inkTertiary)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4).backgroundColor(this.palette.subtleSurface)
            }
          }
          Text('@' + u.username)
            .fontSize(12.2).fontColor(this.palette.inkSecondary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1).alignItems(HorizontalAlign.Start)
        Row({ space: 6 }) {
          Text('看主页')
            .fontSize(11.8).fontColor(this.palette.inkPrimary)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(14)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .onClick(() => { this.dismissKeyboard(); this.onInspectUser(u.username); })
          Text('看他的帖子')
            .fontSize(11.8).fontWeight(500).fontColor(this.palette.activeChipText)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(14)
            .backgroundColor(this.palette.activeChipBg)
            .onClick(() => { this.searchPostsByAuthor(u.username); })
        }
      }
      .width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .onClick(() => { this.dismissKeyboard(); this.onInspectUser(u.username); })
      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 66 })
    }
    .backgroundColor(this.palette.cardSurface)
  }

  @Builder
  private filtersAndSort() {
    // 快捷筛选芯片栏（无边框胶囊，对齐 Android AdvChip）
    Scroll() {
      Row({ space: 8 }) {
        SearchFilterChip({
          label: '仅搜标题',
          active: this.inTitleOnly,
          palette: this.palette,
          onTap: () => {
            this.inTitleOnly = !this.inTitleOnly;
            if (this.hasSearched && this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          }
        })
        SearchFilterChip({
          label: '已解决',
          active: this.solvedOnly,
          palette: this.palette,
          onTap: () => {
            this.solvedOnly = !this.solvedOnly;
            if (this.hasSearched && this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          }
        })
        SearchFilterChip({
          label: '近 7 天',
          active: this.timeWindow === '7d',
          palette: this.palette,
          onTap: () => {
            this.timeWindow = this.timeWindow === '7d' ? '' : '7d';
            if (this.hasSearched && this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          }
        })
        SearchFilterChip({
          label: '近 30 天',
          active: this.timeWindow === '30d',
          palette: this.palette,
          onTap: () => {
            this.timeWindow = this.timeWindow === '30d' ? '' : '30d';
            if (this.hasSearched && this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          }
        })
        SearchFilterChip({
          label: '近一年',
          active: this.timeWindow === '1y',
          palette: this.palette,
          onTap: () => {
            this.timeWindow = this.timeWindow === '1y' ? '' : '1y';
            if (this.hasSearched && this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          }
        })
      }
      .padding({ left: 14, right: 14, top: 6, bottom: 4 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')

    // 可展开「更多筛选」面板
    if (this.showMoreFilters) {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text('版块')
              .fontSize(11)
              .fontColor(this.palette.inkSecondary)
            TextInput({ placeholder: '如 develop', text: this.selectedCategorySlug })
              .fontSize(12.5)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.cardSurface)
              .border({ width: 0.6, color: this.palette.hairline })
              .borderRadius(8)
              .height(34)
              .padding({ left: 10, right: 10 })
              .enterKeyType(EnterKeyType.Search)
              .onChange((v: string) => {
                this.selectedCategorySlug = v;
              })
              .onSubmit(() => {
                this.dismissKeyboard();
                if (this.canSubmitSearch()) {
                  this.executeSearch(true);
                }
              })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 3 }) {
            Text('标签')
              .fontSize(11)
              .fontColor(this.palette.inkSecondary)
            TextInput({ placeholder: '如 人工智能', text: this.tagFilterText })
              .fontSize(12.5)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.cardSurface)
              .border({ width: 0.6, color: this.palette.hairline })
              .borderRadius(8)
              .height(34)
              .padding({ left: 10, right: 10 })
              .enterKeyType(EnterKeyType.Search)
              .onChange((v: string) => {
                this.tagFilterText = v;
              })
              .onSubmit(() => {
                this.dismissKeyboard();
                if (this.canSubmitSearch()) {
                  this.executeSearch(true);
                }
              })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Column({ space: 3 }) {
          Text('@作者')
            .fontSize(11)
            .fontColor(this.palette.inkSecondary)
          TextInput({ placeholder: '输入用户名（如 neo）', text: this.authorFilterText })
            .fontSize(12.5)
            .fontColor(this.palette.inkPrimary)
            .placeholderColor(this.palette.inkTertiary)
            .backgroundColor(this.palette.cardSurface)
            .border({ width: 0.6, color: this.palette.hairline })
            .borderRadius(this.palette.isLightweight ? 0 : 8)
            .height(34)
            .padding({ left: 10, right: 10 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((v: string) => {
              this.authorFilterText = v;
              if (this.skipNextAuthorSuggestFor.length > 0 && v === this.skipNextAuthorSuggestFor) {
                this.skipNextAuthorSuggestFor = '';
                this.clearAuthorSuggestTimer();
                this.authorSuggestions = [];
                return;
              }
              this.skipNextAuthorSuggestFor = '';
              this.scheduleAuthorSuggestions(v);
            })
            .onSubmit(() => {
              this.authorSuggestions = [];
              this.dismissKeyboard();
              if (this.canSubmitSearch()) {
                this.executeSearch(true);
              }
            })

          if (this.authorSuggestions.length > 0) {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.authorSuggestions, (au: TopicUser) => {
                  Row({ space: 5 }) {
                    SmartAvatar({
                      avatarTemplate: au.avatarTemplate,
                      username: au.username,
                      primaryGroupName: au.primaryGroupName,
                      flairUrl: '',
                      sizeVp: 18,
                      palette: this.palette
                    })
                    Text('@' + au.username)
                      .fontSize(12)
                      .fontColor(this.palette.inkPrimary)
                      .maxLines(1)
                  }
                  .padding({ left: 8, right: 9, top: 4, bottom: 4 })
                  .borderRadius(this.palette.isLightweight ? 0 : 12)
                  .backgroundColor(this.palette.cardSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.clearAuthorSuggestTimer();
                    this.authorSuggestSeq += 1;
                    this.skipNextAuthorSuggestFor = au.username;
                    this.authorFilterText = au.username;
                    this.authorSuggestions = [];
                    this.dismissKeyboard();
                    this.executeSearch(true);
                  })
                }, (au: TopicUser) => 'ausug_' + au.username)
              }
              .padding({ top: 4, bottom: 2 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        if (this.topCategoryQuickChips().length > 0 || this.hasAdvFields()) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.topCategoryQuickChips(), (cat: CategoryMeta) => {
                Text(cat.name)
                  .fontSize(11)
                  .fontWeight(this.selectedCategorySlug.toLowerCase() === cat.slug.toLowerCase() ? 600 : FontWeight.Normal)
                  .fontColor(
                    this.selectedCategorySlug.toLowerCase() === cat.slug.toLowerCase()
                      ? this.palette.activeChipText
                      : this.palette.inkSecondary
                  )
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(10)
                  .backgroundColor(
                    this.selectedCategorySlug.toLowerCase() === cat.slug.toLowerCase()
                      ? this.palette.activeChipBg
                      : this.palette.cardSurface
                  )
                  .onClick(() => {
                    if (this.selectedCategorySlug.toLowerCase() === cat.slug.toLowerCase()) {
                      this.selectedCategorySlug = '';
                    } else {
                      this.selectedCategorySlug = cat.slug;
                    }
                    if (this.canSubmitSearch()) {
                      this.executeSearch(true);
                    }
                  })
              }, (cat: CategoryMeta) => cat.id.toString())

              if (this.hasAdvFields()) {
                Text('清空')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#EF4444')
                  .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                  .onClick(() => {
                    this.clearAdvFields();
                  })
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
        }
      }
      .margin({ left: 14, right: 14, top: 6, bottom: 4 })
      .padding(10)
      .borderRadius(12)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.6, color: this.palette.hairline })
      .transition(this.panelTransition())
    }

    // 6 排序 Tabs（1:1 对齐 Android LinDoSectionTabs 横向滚动条，LD-161）
    Scroll() {
      Row({ space: 14 }) {
        ForEach(SEARCH_SORTS, (st: SearchSortTab) => {
          Stack({ alignContent: Alignment.Bottom }) {
            Row() {
              Text(st.label)
                .fontSize(13.4)
                .fontWeight(this.sortKey === st.key ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.sortKey === st.key ? this.palette.inkPrimary : this.palette.inkSecondary)
                .maxLines(1)
            }
            .height(48)
            .alignItems(VerticalAlign.Center)

            Row()
              .width(14)
              .height(3)
              .borderRadius(1.5)
              .backgroundColor(this.sortKey === st.key ? this.palette.tabIndicatorColor : Color.Transparent)
              .animation({
                duration: this.enableAnimations ? 160 : 0,
                curve: Curve.FastOutSlowIn
              })
          }
          .height(48)
          .padding({ left: 3, right: 3 })
          .onClick(() => {
            if (this.sortKey !== st.key) {
              this.sortKey = st.key;
              if (this.hasSearched && this.canSubmitSearch()) {
                this.executeSearch(true);
              }
            }
          })
        }, (st: SearchSortTab) => st.key)
      }
      .padding({ left: 14, right: 14 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .align(Alignment.Start)
    .width('100%')
    .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
  }

  build() {
    Column() {
      Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        GlassTitleBar({
          palette: this.palette,
          heightVp: this.topAvoidVp + 52,
          surfaceColor: this.frostedHeaderBg(),
          surfaceBorder: { width: { bottom: 0.5 }, color: this.palette.hairline },
          surfaceShadow: { radius: 8, color: this.palette.isDark ? '#26000000' : '#0D0F172A', offsetX: 0, offsetY: 2 }
        })
        Column() {
          Row() {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
            }
            .width(48).height(48).borderRadius(24)
            .id('search_back')
            .accessibilityText('返回')
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.6)
              }
            })
            .onClick(() => {
              this.dismissKeyboard();
              this.onClose();
            })

            Text('全站搜索')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)
              .margin({ left: 2 })
          }
          .width('100%')
          .height(52)
          .padding({ left: 4, right: 12 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ top: this.topAvoidVp })
      }
      .width('100%')

      // 42vp 搜索输入栏
      Row({ space: 8 }) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Search', sizeVp: 16, color: this.palette.inkTertiary })
          TextInput({ placeholder: this.userScope ? '输入用户名或昵称查找佬友...' : LinDoCopy.SEARCH_PLACEHOLDER,
            text: this.queryText })
            .padding({ top: 9, bottom: 9 })
            .placeholderColor(this.palette.inkSecondary)
            .fontColor(this.palette.inkPrimary)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .enterKeyType(EnterKeyType.Search)
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .id('global_search_input')
            .onChange((val: string, preview?: PreviewText) => {
              this.inputComposing = (preview?.value.length ?? 0) > 0;
              if (this.inputComposing) {
                this.updateDirectLink();
                return;
              }
              this.queryText = val;
              this.updateDirectLink();
              if (!this.canSubmitSearch()) {
                this.resetSearchResults();
              }
            })
            .onSubmit(() => {
              this.dismissKeyboard();
              if (this.canSubmitSearch()) {
                this.executeSearch(true);
              }
            })

          if (this.queryText.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 17, color: this.palette.inkSecondary })
            }
            .width(48).height(48).borderRadius(24)
            .accessibilityText('清空搜索')
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.6)
              }
            })
            .onClick(() => {
              this.inputComposing = false;
              this.queryText = '';
              this.resetSearchResults();
              this.getUIContext().getFocusController().requestFocus('global_search_input');
            })
          }
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: 42 })
        .padding({ left: 15, right: this.queryText.length > 0 ? 4 : 15 })
        .borderRadius(21)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.6, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)

        Text((this.directRoute !== null && this.directRouteExplicit) ? (this.resolvingPost ? '解析中' : '直达') : LinDoCopy.SEARCH)
          .constraintSize({ minWidth: 64, minHeight: 48 })
          .textAlign(TextAlign.Center).enabled(this.canSubmitSearch())
          .fontSize(14)
          .fontWeight(600)
          .fontColor(this.canSubmitSearch() ? this.palette.activeChipText : this.palette.inkTertiary)
          .padding({ left: 8, right: 8, top: 10, bottom: 10 })
          .stateStyles({
            normal: {
              .opacity(1.0)
            },
            pressed: {
              .opacity(0.65)
            }
          })
          .onClick(() => {
            this.dismissKeyboard();
            if (this.canSubmitSearch()) {
              this.executeSearch(true);
            }
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: 4 })
      .alignItems(VerticalAlign.Center)

      if (this.directRoute !== null) {
        if (this.directPreview !== null && this.directPreview.title.length > 0) {
          Column({ space: 7 }) {
            Row({ space: 8 }) {
              if (this.directPreview.authorUsername.length > 0) {
                SmartAvatar({
                  avatarTemplate: this.directPreview.authorAvatarTemplate,
                  username: this.directPreview.authorUsername,
                  sizeVp: 22,
                  palette: this.palette,
                  onTap: () => {
                    this.lastAvatarTapAtMs = Date.now();
                    if (this.directPreview !== null && this.directPreview.authorUsername.length > 0) {
                      this.dismissKeyboard();
                      this.onInspectUser(this.directPreview.authorUsername);
                    }
                  }
                })
                Text('@' + this.directPreview.authorUsername)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkSecondary)
                  .maxLines(1)
              } else {
                LinDoIcon({ name: 'Link', sizeVp: 14, color: this.palette.activeChipText })
              }
              if (this.directPreview.categoryName.length > 0) {
                Text(this.directPreview.categoryName)
                  .fontSize(11)
                  .fontColor(this.palette.onTonalPill)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(8)
                  .backgroundColor(this.palette.tonalPill)
                  .maxLines(1)
              }
              Text('#' + this.directPreview.postNumber.toString() + ' 楼')
                .fontSize(11)
                .fontColor(this.palette.inkTertiary)
              Blank()
              Text(this.resolvingPost ? '解析中' : '直达 ›')
                .fontSize(11.8)
                .fontWeight(600)
                .fontColor(this.palette.activeChipText)
                .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                .backgroundColor(this.palette.activeChipBg)
                .borderRadius(14)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(this.directPreview.title)
              .fontSize(14.5 * this.fontScale)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            if (this.directPreview.excerpt.length > 0) {
              Text(this.directPreview.excerpt)
                .fontSize(12.5 * this.fontScale)
                .lineHeight(17.5 * this.fontScale)
                .fontColor(this.palette.inkSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            Row({ space: 10 }) {
              Text(this.directLabel())
                .fontSize(11.2)
                .fontColor(this.palette.inkTertiary)
              if (this.directPreview.postsCount > 0) {
                Text(Math.max(0, this.directPreview.postsCount - 1).toString() + ' 回复')
                  .fontSize(11.2)
                  .fontColor(this.palette.inkTertiary)
              }
              if (this.directPreview.likeCount > 0) {
                Text(this.directPreview.likeCount.toString() + ' 赞')
                  .fontSize(11.2)
                  .fontColor(this.palette.inkTertiary)
              }
            }
            .width('100%')
          }
          .margin({ left: 14, right: 14, top: 6, bottom: 4 })
          .padding({ left: 13, right: 13, top: 11, bottom: 11 })
          .border({ width: 0.6, color: this.palette.hairline })
          .borderRadius(12)
          .backgroundColor(this.palette.subtleSurface)
          .alignItems(HorizontalAlign.Start)
          .enabled(!this.resolvingPost)
          .onClick(() => {
            if (Date.now() - this.lastAvatarTapAtMs < 180) {
              return;
            }
            if (this.directRoute !== null) {
              this.openDirectLink(this.directRoute);
            }
          })
        } else {
          Row({ space: 10 }) {
            LinDoIcon({ name: 'Link', sizeVp: 18, color: this.palette.activeChipText })
            Column() {
              Text(this.directLabel())
                .fontSize(13.8).fontWeight(600).fontColor(this.palette.inkPrimary)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.queryText.trim())
                .fontSize(11.5).fontColor(this.palette.inkTertiary)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text(this.resolvingPost ? '解析中' : '打开')
              .fontSize(12).fontColor(this.palette.activeChipText)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .backgroundColor(this.palette.cardSurface).borderRadius(16)
          }
          .margin({ left: 14, right: 14, top: 6, bottom: 4 })
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .border({ width: 0.6, color: this.palette.hairline }).borderRadius(12)
          .backgroundColor(this.palette.subtleSurface)
          .enabled(!this.resolvingPost)
          .onClick(() => {
            if (this.directRoute !== null) {
              this.openDirectLink(this.directRoute);
            }
          })
        }
      }

      Row({ space: 8 }) {
        Row({ space: 2 }) {
          this.scopeOption(false)
          this.scopeOption(true)
        }
        .padding(2).borderRadius(14).backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        if (this.userScope) {
          Text('按用户名或昵称直达主页与帖子')
            .layoutWeight(1).fontSize(11.8).fontColor(this.palette.inkTertiary)
            .textAlign(TextAlign.End).maxLines(2)
        } else {
          Blank()
          SearchFilterChip({
            label: this.hasAdvFields() ? '更多筛选 · 已启用' : '更多筛选',
            active: this.showMoreFilters || this.hasAdvFields(),
            palette: this.palette,
            onTap: () => {
              this.runSafeAnimateTo(200, () => {
                this.showMoreFilters = !this.showMoreFilters;
              });
            }
          })
        }
      }
      .width('100%').padding({ left: 14, right: 14, top: 2, bottom: 2 })

      if (!this.userScope) {
        this.filtersAndSort()
      }

      // 主体区域：草稿变更提示 / 最近搜索 + 热门关键词 / 加载中 / 错误 / 空态 / 搜索结果流
      if (this.hasPendingDraftEdit()) {
        Column() {
          Text('点击搜索或按回车查看结果')
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
            .width('100%')
            .padding(16)
        }
        .layoutWeight(1)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      } else if (!this.hasSearched) {
        Scroll() {
          Column({ space: 0 }) {
            if (this.queryText.trim().length === 0 && this.recentSearches.length > 0) {
              Row() {
                Text('搜索记录')
                  .fontSize(13)
                  .fontColor(this.palette.inkSecondary)
                  .layoutWeight(1)

                Text('清空记录')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.activeChipText)
                  .padding({ left: 8, right: 4, top: 6, bottom: 6 })
                  .onClick(() => {
                    SessionStore.clearSearchHistory(this.currentUsername);
                    this.recentSearches = [];
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 12, top: 10, bottom: 2 })
              .alignItems(VerticalAlign.Center)

              Column({ space: 0 }) {
                ForEach(this.recentSearches, (term: string) => {
                  Row({ space: 8 }) {
                    LinDoIcon({ name: 'HistoryClock', sizeVp: 14, color: this.palette.inkTertiary })
                    Text(term)
                      .fontSize(14)
                      .fontColor(this.palette.inkPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .padding({ top: 9, bottom: 9 })
                      .onClick(() => {
                        this.dismissKeyboard();
                        this.queryText = term;
                        this.executeSearch(true);
                      })
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
                    }
                    .width(38)
                    .height(38)
                    .borderRadius(19)
                    .stateStyles({
                      normal: {
                        .opacity(1.0)
                      },
                      pressed: {
                        .opacity(0.6)
                      }
                    })
                    .onClick(() => {
                      this.recentSearches = SessionStore.removeSearchQuery(this.currentUsername, term);
                    })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 8 })
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor(this.palette.cardSurface)
                  .stateStyles({
                    normal: {
                      .opacity(1.0)
                    },
                    pressed: {
                      .opacity(0.68)
                    }
                  })
                }, (term: string) => 'hist_' + term)
              }
              .width('100%')
            }

            if (this.userScope && this.recentSearches.length === 0) {
              Column({ space: 8 }) {
                LinDoIcon({ name: 'Users', sizeVp: 28, color: this.palette.inkTertiary })
                Text('输入用户名或昵称后点击搜索，快速查看佬友主页或 TA 发布的帖子')
                  .fontSize(13)
                  .lineHeight(19)
                  .fontColor(this.palette.inkSecondary)
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .padding({ left: 28, right: 28, top: 48, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }

            if (!this.userScope) {
              Text('热门搜索关键词')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .width('100%')
                .padding({ left: 16, right: 16, top: 18, bottom: 8 })

              Column() {
                ForEach(HOT_SEARCH_KEYWORD_ROWS, (row: KeywordPairRow, idx: number) => {
                  Column() {
                    Row() {
                      SearchHotKeywordCell({
                        keyword: row.left,
                        palette: this.palette,
                        onTap: () => {
                          this.dismissKeyboard();
                          this.queryText = row.left;
                          this.executeSearch(true);
                        }
                      })
                      .layoutWeight(1)

                      Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

                      SearchHotKeywordCell({
                        keyword: row.right,
                        palette: this.palette,
                        onTap: () => {
                          this.dismissKeyboard();
                          this.queryText = row.right;
                          this.executeSearch(true);
                        }
                      })
                      .layoutWeight(1)
                    }
                    .width('100%')
                    .padding({ left: 6, right: 6 })
                    .alignItems(VerticalAlign.Center)

                    if (idx < HOT_SEARCH_KEYWORD_ROWS.length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                    }
                  }
                }, (row: KeywordPairRow) => row.left)
              }
              .width('100%')

              Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16, top: 8 })
            }
          }
          .padding({ bottom: this.effectiveBottomPad() })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollStart(() => {
          if (this.keyboardHeightVp > 0) {
            this.dismissKeyboard();
          }
        })
      } else if (this.loading) {
        Column() {
          LinDoLoadingIndicator({
            label: '搜索中',
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            compact: false
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.errorMessage.length > 0) {
        Column({ space: 10 }) {
          LinDoLoadFailure({
            message: this.errorMessage,
            palette: this.palette,
            challengeRequired: this.challengeRequired,
            isGuestLogin: this.isGuestAuthBlocked(),
            echRoutingMode: this.echRoutingMode,
            enableNetworkSwitch: !this.isGuestAuthBlocked(),
            onRequireLogin: () => {
              this.onRequireLogin();
            },
            onVerify: () => {
              this.onChallengeRequired();
            },
            onRetry: () => {
              DiscourseClient.prepareForManualRecovery();
              this.executeSearch(true);
            },
            onSwitchModeAndRetry: (nextMode: string) => {
              this.onSwitchNetworkModeAndRetry(nextMode);
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.hits.length === 0 && this.users.length === 0 && this.tagItems.length === 0) {
        Column() {
          LinDoEmptyState({
            message: this.userScope ? '未找到匹配的佬友，试试检查用户名拼写' : '未找到结果，试试其他关键词',
            actionLabel: '',
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.userScope) {
        List() {
          ForEach(this.users, (u: TopicUser) => {
            ListItem() {
              this.directoryCard(u)
            }
          }, (u: TopicUser) => 'dir_' + u.username)
        }
        .layoutWeight(1).width('100%')
        .contentEndOffset(this.effectiveBottomPad())
        .friction(HARMONY_LIST_FRICTION).flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .onScrollStart(() => { this.dismissKeyboard(); })
      } else {
        List({ space: 0 }) {
          if (this.users.length > 0 || this.tagItems.length > 0) {
            ListItem() {
              Column({ space: 8 }) {
                if (this.users.length > 0) {
                  Scroll() {
                    Row({ space: 8 }) {
                      ForEach(this.users, (u: TopicUser) => {
                        Row({ space: 0 }) {
                          Row({ space: 6 }) {
                            SmartAvatar({
                              avatarTemplate: u.avatarTemplate,
                              username: u.username,
                              primaryGroupName: u.primaryGroupName,
                              flairUrl: '',
                              sizeVp: 18,
                              palette: this.palette
                            })
                            Text('@' + u.username)
                              .fontSize(12)
                              .fontColor(this.palette.inkPrimary)
                            if (u.trustLevel >= 0) {
                              Text('Lv' + u.trustLevel.toString())
                                .fontSize(10.5)
                                .fontColor(this.palette.inkTertiary)
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .borderRadius(this.palette.isLightweight ? 0 : 4)
                                .backgroundColor(this.palette.cardSurface)
                            }
                          }
                          .padding({ left: 10, right: 8, top: 5, bottom: 5 })
                          .alignItems(VerticalAlign.Center)
                          .onClick(() => {
                            this.dismissKeyboard();
                            this.onInspectUser(u.username);
                          })

                          Column().width(0.5).height(14).backgroundColor(this.palette.hairline)

                          Text('看帖')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.activeChipText)
                            .padding({ left: 8, right: 10, top: 5, bottom: 5 })
                            .onClick(() => {
                              this.searchPostsByAuthor(u.username);
                            })
                        }
                        .borderRadius(this.palette.isLightweight ? 0 : 16)
                        .backgroundColor(this.palette.subtleSurface)
                        .border({ width: 0.5, color: this.palette.hairline })
                        .alignItems(VerticalAlign.Center)
                      }, (u: TopicUser) => 'su_' + u.username)
                    }
                    .padding({ left: 16, right: 16 })
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring)
                  .width('100%')
                }

                if (this.tagItems.length > 0) {
                  Scroll() {
                    Row({ space: 6 }) {
                      ForEach(this.tagItems, (tg: SearchTagItem) => {
                        Text('#' + tg.name)
                          .fontSize(11.8)
                          .fontColor(this.palette.activeChipText)
                          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                          .borderRadius(12)
                          .backgroundColor(this.palette.subtleSurface)
                          .onClick(() => {
                            this.dismissKeyboard();
                            if (this.onSelectTag !== null) {
                              this.onSelectTag(tg.name);
                            } else {
                              this.tagFilterText = '';
                              this.queryText = 'tags:' + tg.name;
                              this.executeSearch(true);
                            }
                          })
                      }, (tg: SearchTagItem) => 'st_' + tg.name)
                    }
                    .padding({ left: 16, right: 16 })
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring)
                  .width('100%')
                }

                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
              }
              .width('100%')
              .padding({ top: 8, bottom: 2 })
            }
          }

          ForEach(this.hits, (hit: SearchHitItem, idx: number) => {
            ListItem() {
              Column() {
                Column({ space: 0 }) {
                  // Row 1: 26vp 头像 + username + (#floor · time) + 版块
                  Row({ space: 0 }) {
                    if (!this.hideAvatars) {
                      SmartAvatar({
                        avatarTemplate: hit.avatarTemplate,
                        username: hit.username.length > 0 ? hit.username : 'L',
                        flairUrl: '',
                        sizeVp: 26,
                        palette: this.palette,
                        onTap: () => {
                          this.lastAvatarTapAtMs = Date.now();
                          if (hit.username.trim().length > 0) {
                            this.dismissKeyboard();
                            this.onInspectUser(hit.username);
                          }
                        }
                      })
                      Column().width(8)
                    }
                    Text(hit.username.length > 0 ? hit.username : 'linux.do')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(1)
                      .flexShrink(0)
                      .onClick(() => {
                        this.lastAvatarTapAtMs = Date.now();
                        if (hit.username.trim().length > 0) {
                          this.dismissKeyboard();
                          this.onInspectUser(hit.username);
                        }
                      })
                    if (this.formatHitMeta(hit).length > 0) {
                      Text(this.formatHitMeta(hit))
                        .fontSize(11.2)
                        .fontColor(this.palette.inkTertiary)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    } else {
                      Blank()
                    }
                    if (this.hasCategoryForId(hit.categoryId)) {
                      Row({ space: 4 }) {
                        LinDoIcon({
                          name: this.categoryVisualForId(hit.categoryId).iconName,
                          sizeVp: 12,
                          color: this.categoryVisualForId(hit.categoryId).colorHex
                        })
                        if (this.isCategoryRestrictedForId(hit.categoryId)) {
                          LinDoIcon({ name: 'FaLock', sizeVp: 10, color: this.palette.inkSecondary })
                        }
                        Text(this.categoryNameForId(hit.categoryId))
                          .fontSize(12.5)
                          .fontColor(this.palette.inkSecondary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 120 })
                      }
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Column().height(7)

                  // Row 2: 标题（已访问话题降暗）
                  Text(hit.title.length > 0 ? hit.title : '话题 #' + hit.topicId.toString())
                    .fontSize(15.2 * this.readingScale())
                    .fontWeight(600)
                    .fontColor(this.isHitOpened(hit) ? this.palette.inkSecondary : this.palette.inkPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  // Row 3: 摘要 12.6fp / 18fp / 最多 2 行
                  if (hit.blurb.trim().length > 0) {
                    Column().height(4)
                    Text(hit.blurb.trim())
                      .fontSize(12.6 * this.readingScale())
                      .lineHeight(18 * this.readingScale())
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }

                  // Row 4: 点赞数（>0 时）& N 条讨论（仅在 likeCount > 0 || postsCount > 1 时显示）
                  if (hit.likeCount > 0 || hit.postsCount > 1) {
                    Column().height(7)
                    Row({ space: 12 }) {
                      if (hit.likeCount > 0) {
                        Row({ space: 3 }) {
                          LinDoIcon({ name: 'Heart', sizeVp: 12, color: this.palette.inkTertiary })
                          Text(hit.likeCount.toString())
                            .fontSize(11.2)
                            .fontColor(this.palette.inkTertiary)
                        }
                        .alignItems(VerticalAlign.Center)
                      }

                      Row({ space: 3 }) {
                        LinDoIcon({ name: 'MessageCircle', sizeVp: 12, color: this.palette.inkTertiary })
                        Text(Math.max(1, hit.postsCount).toString() + ' 条讨论')
                          .fontSize(11.2)
                          .fontColor(this.palette.inkTertiary)
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 13, bottom: 13 })
                .alignItems(HorizontalAlign.Start)
                .backgroundColor(this.palette.cardSurface)
                .stateStyles({
                  normal: {
                    .opacity(1.0)
                  },
                  pressed: {
                    .opacity(0.68)
                  }
                })
                .onClick(() => {
                  if (Date.now() - this.lastAvatarTapAtMs < 180) {
                    return;
                  }
                  this.dismissKeyboard();
                  this.markHitOpened(hit);
                  this.onOpenTopicFloor(hit.topicId, hit.postNumber);
                })

                if (!this.isLastHit(idx)) {
                  Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                }
              }
            }
          }, (hit: SearchHitItem, idx: number) =>
            hit.topicId.toString() + '_' + hit.postNumber.toString() + '_' +
              (this.isHitOpened(hit) ? 'v' : 'u') + '_' + (this.isLastHit(idx) ? 'L' : 'M'))

          if (this.hits.length > 0) {
            ListItem() {
              LinearPulseLoadingFooter({
                loading: this.loadingMore,
                atEnd: !this.hasMorePosts && !this.loadMoreError && this.hits.length > 0,
                hasMore: this.hasMorePosts,
                isError: this.loadMoreError,
                challengeRequired: this.loadMoreChallenge,
                doneText: this.searchEndDoneText(),
                palette: this.palette,
                enableAnimations: this.enableAnimations,
                onLoadMore: () => {
                  this.executeSearch(false);
                },
                onVerify: () => {
                  this.onChallengeRequired();
                }
              })
            }
          }

          ListItem() {
            Column().height(this.effectiveBottomPad())
          }
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .cachedCount(HARMONY_LIST_CACHED_COUNT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollStart(() => {
          if (this.keyboardHeightVp > 0) {
            this.dismissKeyboard();
          }
        })
        .onScrollIndex((_start: number, end: number) => {
          this.handleScrollIndex(end);
        })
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
  }
}
