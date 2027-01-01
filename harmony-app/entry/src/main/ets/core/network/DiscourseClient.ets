// Harmony Discourse client coordinator: delegates caches/services to ./discourse/* (remaining ops planned for Phase-2).
import { MarkdownUploadController } from '../compose/ComposerUploadGuard';
import { LindoCoreSyncDispatcher } from './LindoCoreBridge';
import {
  DiscourseCallResult,
  DiscourseHttpReply,
  DiscourseHttpSpec,
  LindoDiscourseClient
} from './LindoDiscourseClient';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { QrLoginCodec, QrLoginPayload } from '../auth/QrLoginCodec';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { SessionStore } from '../storage/SessionStore';
import {
  buildChatAttachment,
  ChatAttachment,
  ChatMessage,
  ChatRuntimeStore,
  DirectChatSnapshot,
  DirectChatUnread,
  ForumChatTemplate,
  parseChatMessages,
  parseChatMessagesFromCoreDto
} from './DirectChatUnread';
import { LinuxDoEmojiCatalog, ServerEmojiEntry } from '../site/LinuxDoEmojiCatalog';
import {
  asArray,
  asRecord,
  BookmarkRowItem,
  BoostInputStats,
  CategoryMeta,
  CloudDraftItem,
  CurrentUserProfile,
  FeedSortKey,
  LatestFeedSubFilter,
  FollowFeedRow,
  GrantedBadgeItem,
  NotificationItem,
  parseCookedSegments,
  PollModel,
  PollOptionModel,
  PostBoostChip,
  PostItem,
  PostReactionChip,
  PostRevisionModel,
  PrivateMessageBoxKey,
  PublicUserCardModel,
  ReactionUserEntry,
  ReactionUserGroup,
  readBool,
  readNonEmptyStr,
  readNum,
  readPositiveNum,
  readStr,
  SearchHitItem,
  SearchTagItem,
  stripHtmlToPlainText,
  TopicDetail,
  TopicMapInfo,
  TopicMapLink,
  TopicMapParticipant,
  TopicSummary,
  TopicUser,
  TopPeriodKey,
  UserActivityRow
} from '../model/LinuxDoModels';
import { ArkWebApiBridge } from './ArkWebApiBridge';
import { HarmonyMessageBusClient } from './HarmonyMessageBusClient';
import { NetworkPolicyEngine } from './NetworkPolicyEngine';
import {
  BridgeHttpResponse,
  ColdStartSessionRescueDecision,
  evaluateColdStartSessionRescue
} from './WebBridgeContract';

import {
  ApiResult,
  BookmarkPageResult,
  buildCustomRangeTopSearchQuery,
  CustomRangeTopCacheEntry,
  SearchCache,
  DraftLookup,
  FeedPageResult,
  GlobalSearchBundle,
  NotificationPageResult,
  RawPostEditSnapshot,
  TagChoices,
  TimingsSendResult,
  UploadMediaResult,
  UserSummaryStats
} from './discourse/DiscourseClientModels';
import { DiscourseMappers } from './discourse/DiscourseMappers';
import { TopicBookmarkIdCache } from './discourse/TopicBookmarkIdCache';
import { AvatarCache } from './discourse/AvatarCache';
import { UploadShortUrlResolver } from './discourse/UploadShortUrlResolver';
import { NotificationReadQueue } from './discourse/NotificationReadQueue';
import { NotificationService } from './discourse/NotificationService';
import { SearchService } from './discourse/SearchService';
import { AuthExchangeService } from './discourse/AuthExchangeService';
export {
  ApiResult,
  BookmarkPageResult,
  buildCustomRangeTopSearchQuery,
  DraftLookup,
  FeedPageResult,
  GlobalSearchBundle,
  NotificationPageResult,
  RawPostEditSnapshot,
  TagChoices,
  TimingsSendResult,
  UploadMediaResult,
  UserSummaryStats
} from './discourse/DiscourseClientModels';

export class DiscourseClient {
  private static readonly searchPostCache = new SearchCache<PostItem>();
  private static readonly readHistoryPageZero = new SearchCache<FeedPageResult>();
  private static readonly pendingReadHistory = new Map<string, Promise<ApiResult<FeedPageResult>>>();
  private static readonly BASE_URL: string = 'https://linux.do';
  private static base64Helper: util.Base64Helper = new util.Base64Helper();
  private static readonly MAX_CUSTOM_TOP_CACHE: number = 60;
  private static readonly CUSTOM_TOP_RANGE_CACHE_TTL_MS: number = 5 * 60_000;
  public static readonly AUTHOR_FEEDBACK_USERNAME: string = 'jedilus';
  private static categoryCache: Map<number, CategoryMeta> = new Map<number, CategoryMeta>();
  private static followFeedCursors: Map<string, string> = new Map<string, string>();
  private static userFollowFeedActivityCursors: Map<string, string> = new Map<string, string>();
  private static customRangeTopCache: Map<string, CustomRangeTopCacheEntry> = new Map<string, CustomRangeTopCacheEntry>();
  static get pendingMarkReadQueue(): number[] { return NotificationReadQueue.pendingMarkReadQueue; }
  private static topicReadFloorListener: ((topicId: number, maxFloor: number) => void) | null = null;

  static setTopicReadFloorListener(listener: ((topicId: number, maxFloor: number) => void) | null): void {
    DiscourseClient.topicReadFloorListener = listener;
  }

  static getCachedTopicBookmarkId(topicId: number): number {
    return TopicBookmarkIdCache.get(topicId);
  }

  private static putTopicBookmarkId(topicId: number, bookmarkId: number): void {
    TopicBookmarkIdCache.put(topicId, bookmarkId);
  }

  private static removeTopicBookmarkIdByBookmarkId(bookmarkId: number): void {
    TopicBookmarkIdCache.removeByBookmarkId(bookmarkId);
  }

  static clearAccountScopedCaches(): void {
    SearchService.clearCaches();
    DiscourseClient.readHistoryPageZero.clear();
    DiscourseClient.pendingReadHistory.clear();
    DiscourseClient.searchPostCache.clear();
    DiscourseClient.categoryCache.clear();
    DiscourseClient.followFeedCursors.clear();
    DiscourseClient.userFollowFeedActivityCursors.clear();
    TopicBookmarkIdCache.clear();
    DiscourseClient.customRangeTopCache.clear();
    AvatarCache.clearNegative();
    NotificationReadQueue.clear();
    ChatRuntimeStore.clear();
  }

  private static putSinglePostCache(topicId: number, post: PostItem): void {
    TopicBookmarkIdCache.putSinglePost(topicId, post);
  }

  static getCachedSinglePostByNumber(topicId: number, postNumber: number): PostItem | null {
    return TopicBookmarkIdCache.getSinglePost(topicId, postNumber);
  }

  static cacheUserAvatar(username: string, avatarTemplate: string): void {
    AvatarCache.cache(username, avatarTemplate);
  }

  static getCachedUserAvatar(username: string): string {
    return AvatarCache.get(username);
  }

  static normalizeShortUploadKey(rawUrl: string): string {
    return UploadShortUrlResolver.normalizeShortUploadKey(rawUrl);
  }

  static resolveUploadShortUrl(rawUrl: string): Promise<string> {
    return UploadShortUrlResolver.resolve(rawUrl, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static resolveUserAvatarTemplate(username: string): Promise<string> {
    return AvatarCache.resolve(username, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static ensureNotificationOwner(username: string): void {
    NotificationReadQueue.ensureOwner(username);
  }

  static setNotificationReadLedgerPersister(cb: ((encoded: string) => void) | null): void {
    NotificationReadQueue.onPersist = cb;
  }

  static restoreNotificationReadLedger(encoded: string): boolean {
    return NotificationReadQueue.restoreLedger(encoded);
  }

  static adjustExternalServerUnreadCount(serverReportedUnread: number): number {
    return NotificationReadQueue.adjustExternalServerUnreadCount(serverReportedUnread);
  }

  static acknowledgeLocalNotificationRead(notificationId: number): void {
    NotificationReadQueue.acknowledgeLocal(notificationId);
  }

  static acknowledgeAllNotificationsRead(knownIds: number[]): void {
    NotificationReadQueue.acknowledgeAll(knownIds);
  }

  static isNotificationAutoReadableByFloor(item: NotificationItem): boolean {
    return NotificationReadQueue.isAutoReadableByFloor(item);
  }

  static enqueueAutoMarkNotificationRead(notificationId: number): void {
    NotificationReadQueue.enqueue(notificationId, (id: number, bg: boolean) => DiscourseClient.markNotificationRead(id, bg));
  }

  static resumeNotificationReads(): void {
    NotificationReadQueue.resume((id: number, bg: boolean) => DiscourseClient.markNotificationRead(id, bg));
  }

  static overlayNotificationReadStates(
    items: NotificationItem[],
    confirmedFloorMap: Map<number, number>
  ): NotificationItem[] {
    return NotificationReadQueue.overlayReadStates(
      items,
      confirmedFloorMap,
      (id: number, bg: boolean) => DiscourseClient.markNotificationRead(id, bg)
    );
  }

  static resolveAuthoritativeUnreadCount(
    pageZeroItems: NotificationItem[],
    previousCachedCount: number,
    pageSizeLimit: number = 60
  ): number {
    return NotificationReadQueue.resolveAuthoritativeUnreadCount(pageZeroItems, previousCachedCount, pageSizeLimit);
  }

  static getServerRateLimitUntilMs(): number {
    return NetworkPolicyEngine.getServerRateLimitUntilMs();
  }

  static getCfBlockUntilMs(): number {
    return NetworkPolicyEngine.getCfBlockUntilMs(Date.now());
  }

  static prepareForManualRecovery(explicitRetry: boolean = true): void {
    ArkWebApiBridge.shared().clearManualRecoveryCooldowns(explicitRetry);
  }

  /**
   * 手动测试当前网络与论坛连通性（经 Rust `fetch_community_about` 单通道）。
   */
  static async testForumConnection(): Promise<ApiResult<string>> {
    const params: Record<string, Object> = {};
    params['background'] = false;
    params['noCache'] = true;
    let timerId: number = -1;
    const timeoutPromise: Promise<DiscourseCallResult | null> = new Promise<DiscourseCallResult | null>(
      (resolve: (v: DiscourseCallResult | null) => void) => {
        timerId = setTimeout(() => {
          timerId = -1;
          resolve(null);
        }, 15_000);
      }
    );
    const reqPromise: Promise<DiscourseCallResult | null> = DiscourseClient.callDiscourse(
      'fetch_community_about',
      params
    ).catch((): DiscourseCallResult | null => null);
    let res: DiscourseCallResult | null = null;
    try {
      res = await Promise.race([reqPromise, timeoutPromise]);
    } finally {
      if (timerId !== -1) {
        clearTimeout(timerId);
        timerId = -1;
      }
    }
    if (res === null || (!res.ok && res.status <= 0 && !res.isChallenge)) {
      return new ApiResult<string>(false, '站点连接未完成，请检查当前网络', res !== null ? res.status : 0, '站点连接未完成，请检查当前网络');
    }
    if (!res.ok && res.status === 429 && !res.isChallenge && (res.errorCode === 'rate_limited' || res.errorCode === 'local_cooldown')) {
      return new ApiResult<string>(false, '请求暂缓，请在冷却结束后再试', 429, '请求暂缓，请在冷却结束后再试');
    }
    const statusCode: number = res.status > 0 ? res.status : (res.ok ? 200 : 0);
    const statusLabel: string = statusCode > 0 ? ('HTTP ' + statusCode.toString()) : '状态未知';
    const challengeSuffix: string = res.isChallenge ? ' · 当前请求需要验证' : '';
    const msg: string = '站点已响应 · ' + statusLabel + challengeSuffix;
    return new ApiResult<string>(true, msg, statusCode, '', res.isChallenge, false);
  }

  // ArkWebApiBridge owns scheduling, coalescing and rate accounting per physical response.
  private static executeReadHttp(
    url: string,
    headers?: Map<string, string>,
    isBackground: boolean = false,
    referer: string = '',
    singleAttempt: boolean = false
  ): Promise<BridgeHttpResponse> {
    return ArkWebApiBridge.shared().executeHttp(url, 'GET', headers, '', isBackground, referer, { singleAttempt: singleAttempt });
  }

  static getCategoryById(id: number): CategoryMeta | undefined {
    return DiscourseClient.categoryCache.get(id);
  }

  static serializeCategoriesSnapshot(list: CategoryMeta[]): string {
    const rows: Array<Record<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      const c: CategoryMeta = list[i];
      const subRows: Array<Record<string, Object>> = [];
      for (let j = 0; j < c.subcategories.length; j++) {
        const s: CategoryMeta = c.subcategories[j];
        subRows.push({
          'id': s.id,
          'name': s.name,
          'slug': s.slug,
          'colorHex': s.colorHex,
          'parentCategoryId': s.parentCategoryId,
          'readRestricted': s.readRestricted
        });
      }
      rows.push({
        'id': c.id,
        'name': c.name,
        'slug': c.slug,
        'colorHex': c.colorHex,
        'parentCategoryId': c.parentCategoryId,
        'readRestricted': c.readRestricted,
        'subcategories': subRows
      });
    }
    return JSON.stringify(rows);
  }

  static hydrateCachedCategories(rawJson: string): CategoryMeta[] {
    if (rawJson.trim().length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(rawJson) as Object;
      const arr: Object[] = asArray(parsed);
      const out: CategoryMeta[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const c: CategoryMeta = new CategoryMeta();
        c.id = readNum(rec, 'id', 0);
        c.name = readStr(rec, 'name', '');
        c.slug = readStr(rec, 'slug', '');
        c.colorHex = readStr(rec, 'colorHex', '0088CC');
        c.parentCategoryId = readNum(rec, 'parentCategoryId', 0);
        c.readRestricted = readBool(rec, 'readRestricted', false);
        const subArr: Object[] = asArray(rec['subcategories']);
        for (let j = 0; j < subArr.length; j++) {
          const sr: Record<string, Object> | null = asRecord(subArr[j]);
          if (sr === null) {
            continue;
          }
          const s: CategoryMeta = new CategoryMeta();
          s.id = readNum(sr, 'id', 0);
          s.name = readStr(sr, 'name', '');
          s.slug = readStr(sr, 'slug', '');
          s.colorHex = readStr(sr, 'colorHex', '0088CC');
          s.parentCategoryId = readNum(sr, 'parentCategoryId', c.id);
          s.readRestricted = readBool(sr, 'readRestricted', false);
          if (s.id > 0) {
            DiscourseClient.categoryCache.set(s.id, s);
            c.subcategories.push(s);
          }
        }
        if (c.id > 0) {
          DiscourseClient.categoryCache.set(c.id, c);
          out.push(c);
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static backfillTopicCategories(list: TopicSummary[]): TopicSummary[] {
    let changed: boolean = false;
    const out: TopicSummary[] = [];
    for (let i = 0; i < list.length; i++) {
      const t: TopicSummary = list[i];
      const cached: CategoryMeta | undefined = DiscourseClient.categoryCache.get(t.categoryId);
      if (cached !== undefined && (t.categoryName !== cached.name || t.categoryColorHex !== cached.colorHex)) {
        const copy: TopicSummary = t.clone();
        copy.categoryName = cached.name;
        copy.categoryColorHex = cached.colorHex;
        out.push(copy);
        changed = true;
      } else {
        out.push(t);
      }
    }
    return changed ? out : list;
  }

  private static resolveCleanTopicTitle(rec: Record<string, Object> | null): string {
    return DiscourseMappers.resolveCleanTopicTitle(rec);
  }

  static async fetchCurrentUser(): Promise<ApiResult<CurrentUserProfile>> {
    const bridge = ArkWebApiBridge.shared();
    const generation = bridge.getSessionGen();
    const initialToken = ArkWebApiBridge.extractCookieValue(bridge.readCookies(), '_t');
    let resp = await bridge.executeHttp(DiscourseClient.BASE_URL + '/session/current.json', 'GET');
    let result = DiscourseClient.parseCurrentUser(resp);

    // Single-track Core decision (`crates/lindo-core/src/domains/session_auth.rs`):
    // 冷启动未刷盘旧 SQLite `_t`（含首拍公开读已触发 `Set-Cookie: _t=; Max-Age=0` 清空浏览器 `_t`
    // 导致 `initialToken === ""` 的场景）统一交由 Core 判定是否执行单次独立持久化备份救援。
    const activeOwner: string = bridge.accountOwner();
    const lastUsername: string = SessionStore.loadLastUsername();
    const ownerHint: string = activeOwner !== 'guest' && activeOwner.trim().length > 0
      ? activeOwner
      : lastUsername;
    const rescueDecision: ColdStartSessionRescueDecision = evaluateColdStartSessionRescue(
      result.authRequired,
      bridge.isSigningIn(),
      generation === bridge.getSessionGen(),
      initialToken,
      bridge.peekLastPersistedRuntimeT(),
      activeOwner,
      lastUsername,
      bridge.hasFallbackRecoveryCandidate(ownerHint)
    );
    if (rescueDecision.shouldAttempt) {
      const rescued: boolean = await bridge.tryRecoverSessionWithFallbackCookie(
        generation,
        rescueDecision.failedTokenForRescue,
        rescueDecision.preferredOwner
      );
      if (rescued && !bridge.isSigningIn()) {
        const retryGen: number = bridge.getSessionGen();
        const retryInitialT: string = ArkWebApiBridge.extractCookieValue(bridge.readCookies(), '_t');
        resp = await bridge.executeHttp(DiscourseClient.BASE_URL + '/session/current.json', 'GET');
        result = DiscourseClient.parseCurrentUser(resp);
        if (result.ok && result.data !== null) {
          if (retryGen !== bridge.getSessionGen() || bridge.isSigningIn()) {
            return new ApiResult<CurrentUserProfile>(false, null, 0, '登录状态已变化');
          }
          const retryPostT: string = ArkWebApiBridge.extractCookieValue(bridge.readCookies(), '_t');
          bridge.setCsrfOwner(result.data.username, retryInitialT.length > 0 &&
            (retryInitialT === retryPostT || bridge.peekSameSessionRotatedFromToken(retryGen, retryPostT) === retryInitialT || retryPostT.length > 0));
          const confirmedRetryGen: number = bridge.getSessionGen();
          await bridge.persistAuthCookiesToStore(false, retryInitialT !== retryPostT ? retryInitialT : '');
          if (bridge.getSessionGen() !== confirmedRetryGen || bridge.isSigningIn()) {
            return new ApiResult<CurrentUserProfile>(false, null, 0, '登录状态已变化');
          }
          return result;
        }
      }
    }

    if (result.ok && result.data !== null) {
      if (generation !== bridge.getSessionGen() || bridge.isSigningIn()) {
        return new ApiResult<CurrentUserProfile>(false, null, 0, '登录状态已变化');
      }
      const postToken: string = ArkWebApiBridge.extractCookieValue(bridge.readCookies(), '_t');
      if (initialToken.length > 0 && postToken.length > 0 && initialToken !== postToken) {
        bridge.recordSameSessionRotation(generation, initialToken, postToken);
      }
      // 同会话内（含 /session/current.json 自身触发的 10 分钟 _t 轮换）确认已持有的登录态绝不误增 sessionGen
      const confirmedExisting: boolean = initialToken.length > 0 && (
        initialToken === postToken ||
        bridge.peekSameSessionRotatedFromToken(generation, postToken) === initialToken ||
        postToken.length > 0
      );
      bridge.setCsrfOwner(result.data.username, confirmedExisting);
      const confirmedGeneration = bridge.getSessionGen();
      await bridge.persistAuthCookiesToStore(false, (initialToken.length > 0 && initialToken !== postToken) ? initialToken : '');
      if (bridge.getSessionGen() !== confirmedGeneration || bridge.isSigningIn()) {
        return new ApiResult<CurrentUserProfile>(false, null, 0, '登录状态已变化');
      }
    }
    return result;
  }

  private static parseCurrentUser(resp: BridgeHttpResponse): ApiResult<CurrentUserProfile> {
    return DiscourseMappers.parseCurrentUser(resp);
  }

  private static mapDiscourseCategory(rec: Record<string, Object>): CategoryMeta {
    return DiscourseMappers.mapDiscourseCategory(rec, DiscourseClient.categoryCache);
  }

  static async fetchCategories(isBackground: boolean = false): Promise<ApiResult<CategoryMeta[]>> {
    const params: Record<string, Object> = {};
    params['background'] = isBackground;
    params['preferCategoriesJson'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_site_categories', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<CategoryMeta[]>(res, '加载版块列表失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawCats: Object[] = asArray(root !== null ? root['categories'] : null);
    const result: CategoryMeta[] = [];
    for (let i = 0; i < rawCats.length; i++) {
      const catRec: Record<string, Object> | null = asRecord(rawCats[i]);
      if (catRec === null) {
        continue;
      }
      const meta: CategoryMeta = DiscourseClient.mapDiscourseCategory(catRec);
      if (meta.id > 0) {
        DiscourseClient.categoryCache.set(meta.id, meta);
        result.push(meta);
      }
    }
    return new ApiResult<CategoryMeta[]>(true, result, res.status);
  }

  static async fetchTopicFeed(
    sort: FeedSortKey,
    period: TopPeriodKey,
    categoryId: number,
    categorySlug: string,
    page: number,
    tag: string = '',
    username: string = '',
    isBackground: boolean = false,
    singleAttempt: boolean = false,
    latestSubFilter: LatestFeedSubFilter = 'activity'
  ): Promise<ApiResult<FeedPageResult>> {
    const cleanTag: string = tag.trim();
    const cleanPage: number = Math.max(0, page);
    const params: Record<string, Object> = {};
    params['sort'] = sort;
    params['page'] = cleanPage;
    params['background'] = isBackground;
    if (singleAttempt) {
      params['singleAttempt'] = true;
    }

    if (sort === 'follow') {
      const cleanUser: string = username.trim();
      if (cleanUser.length === 0 || cleanUser.toLowerCase() === 'linuxdo_user') {
        return new ApiResult<FeedPageResult>(false, null, 401, '该内容需要登录后查看', false, true);
      }
      const cursorPrefix: string = cleanUser.toLowerCase() + ':';
      if (cleanPage > 0) {
        const savedCursor: string | undefined = DiscourseClient.followFeedCursors.get(cursorPrefix + cleanPage.toString());
        if (savedCursor === undefined) {
          const emptyPage: FeedPageResult = new FeedPageResult();
          emptyPage.hasMore = false;
          emptyPage.nextPage = cleanPage + 1;
          return new ApiResult<FeedPageResult>(true, emptyPage, 200);
        }
        if (savedCursor.length > 0) {
          params['createdBefore'] = savedCursor;
        }
      }
      params['username'] = cleanUser;
      const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_topic_feed', params);
      if (!res.ok) {
        return DiscourseClient.discourseFailureToApiResult<FeedPageResult>(res, '加载关注动态失败');
      }
      const root: Record<string, Object> | null = asRecord(res.data);
      const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
      const hasMore: boolean = readBool(root, 'hasMore', false);
      const nextCursor: string = readStr(root, 'nextCursor', '').trim();
      if (cleanPage === 0 && !isBackground) {
        const staleKeys: string[] = [];
        DiscourseClient.followFeedCursors.forEach((_v: string, k: string) => {
          if (k.startsWith(cursorPrefix)) {
            staleKeys.push(k);
          }
        });
        for (let i = 0; i < staleKeys.length; i++) {
          DiscourseClient.followFeedCursors.delete(staleKeys[i]);
        }
      }
      const nextKey: string = cursorPrefix + (cleanPage + 1).toString();
      if (!isBackground) {
        if (hasMore) {
          DiscourseClient.followFeedCursors.set(nextKey, nextCursor);
        } else {
          DiscourseClient.followFeedCursors.delete(nextKey);
        }
      }
      const pageRes: FeedPageResult = new FeedPageResult();
      pageRes.hasMore = hasMore;
      pageRes.nextPage = cleanPage + 1;
      const lowerTag: string = cleanTag.toLowerCase();
      for (let i = 0; i < rawTopics.length; i++) {
        const rec: Record<string, Object> | null = asRecord(rawTopics[i]);
        if (rec === null) {
          continue;
        }
        const item: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(rec);
        const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(item.categoryId);
        const catOk: boolean = categoryId <= 0 || item.categoryId === categoryId ||
          (cachedCat !== undefined && cachedCat.parentCategoryId === categoryId);
        let tagOk: boolean = cleanTag.length === 0;
        if (!tagOk) {
          for (let j = 0; j < item.tags.length; j++) {
            if (item.tags[j].toLowerCase() === lowerTag) {
              tagOk = true;
              break;
            }
          }
        }
        if (catOk && tagOk) {
          pageRes.topics.push(item);
        }
      }
      return new ApiResult<FeedPageResult>(true, pageRes, res.status);
    }

    if (categoryId > 0) {
      params['categoryId'] = categoryId;
      const catMeta: CategoryMeta | undefined = DiscourseClient.categoryCache.get(categoryId);
      const effectiveSlug: string = categorySlug.trim().length > 0
        ? categorySlug.trim()
        : (catMeta !== undefined ? catMeta.slug : '');
      if (effectiveSlug.length > 0) {
        params['categorySlug'] = effectiveSlug;
      }
      if (catMeta !== undefined && catMeta.parentCategoryId > 0 && effectiveSlug.length > 0 && !effectiveSlug.includes('/')) {
        const parentMeta: CategoryMeta | undefined = DiscourseClient.categoryCache.get(catMeta.parentCategoryId);
        if (parentMeta !== undefined && parentMeta.slug.length > 0) {
          params['parentCategorySlug'] = parentMeta.slug;
        }
      }
    }
    if (cleanTag.length > 0) {
      params['tag'] = cleanTag;
    }
    if (sort === 'top') {
      params['topPeriod'] = period;
    } else if (sort === 'latest' && latestSubFilter !== 'activity') {
      params['order'] = 'created';
      if (latestSubFilter === 'unanswered') {
        params['maxPosts'] = 1;
      }
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_topic_feed', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<FeedPageResult>(res, '加载话题列表失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
    const pageRes: FeedPageResult = new FeedPageResult();
    pageRes.hasMore = readBool(root, 'hasMore', false);
    pageRes.nextPage = cleanPage + 1;
    pageRes.mutedCategoryNewFallback = readBool(root, 'mutedCategoryNewFallback', false);
    for (let i = 0; i < rawTopics.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (rec !== null) {
        pageRes.topics.push(DiscourseClient.mapDiscourseTopicSummary(rec));
      }
    }
    return new ApiResult<FeedPageResult>(true, pageRes, res.status);
  }

  static resolveCategorySearchSlug(categoryId: number, fallbackSlug: string = ''): string {
    if (categoryId <= 0) {
      return '';
    }
    const cat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(categoryId);
    if (cat === undefined) {
      const cleanFallback: string = fallbackSlug.trim().replace(/\//g, ':');
      return cleanFallback.length > 0 ? cleanFallback : categoryId.toString();
    }
    if (cat.parentCategoryId > 0 && cat.slug.length > 0 && !cat.slug.includes('/')) {
      const parent: CategoryMeta | undefined = DiscourseClient.categoryCache.get(cat.parentCategoryId);
      if (parent !== undefined && parent.slug.length > 0) {
        return parent.slug + ':' + cat.slug;
      }
    }
    if (cat.slug.length > 0) {
      return cat.slug.replace(/\//g, ':');
    }
    return cat.id.toString();
  }

  /**
   * `LD-091` 自定义日期区间热榜：委托统一 Rust `fetch_custom_range_top_topics`，
   * 强制携带 `Discourse-Background: true`、5 分钟内存缓存（60 条上限）、游客态零请求。
   */
  static async fetchCustomRangeTopTopics(
    afterDate: string,
    beforeDate: string,
    orderBy: string = 'likes',
    categoryId: number = 0,
    categorySlug: string = '',
    tag: string = '',
    page: number = 1,
    forceRefresh: boolean = false
  ): Promise<ApiResult<FeedPageResult>> {
    if (!ArkWebApiBridge.shared().hasAuthCookie()) {
      return new ApiResult<FeedPageResult>(false, null, 401, '自定义时间范围基于站内搜索，请登录后使用', false, true);
    }
    const resolvedCatSlug: string = categoryId > 0
      ? DiscourseClient.resolveCategorySearchSlug(categoryId, categorySlug)
      : '';
    let query: string = '';
    try {
      query = buildCustomRangeTopSearchQuery(afterDate, beforeDate, orderBy, resolvedCatSlug, tag);
    } catch (err) {
      const msg: string = err instanceof Error && err.message.length > 0 ? err.message : '自定义日期范围格式无效';
      return new ApiResult<FeedPageResult>(false, null, 400, msg);
    }
    if (query.length === 0) {
      return new ApiResult<FeedPageResult>(false, null, 400, '自定义日期范围格式无效');
    }
    const safePage: number = Math.max(1, Math.floor(page));
    const nowMs: number = Date.now();
    const cacheKey: string = ArkWebApiBridge.shared().getSessionGen().toString() + '|' + query + '|' + safePage.toString();
    if (!forceRefresh) {
      const hit: CustomRangeTopCacheEntry | undefined = DiscourseClient.customRangeTopCache.get(cacheKey);
      if (hit !== undefined && (nowMs - hit.cachedAtMs) <= DiscourseClient.CUSTOM_TOP_RANGE_CACHE_TTL_MS) {
        return new ApiResult<FeedPageResult>(true, hit.page, 200);
      }
    }
    const params: Record<string, Object> = {};
    params['afterDate'] = afterDate;
    params['beforeDate'] = beforeDate;
    params['orderBy'] = orderBy;
    params['page'] = safePage;
    params['background'] = true;
    if (resolvedCatSlug.length > 0) {
      params['categorySlug'] = resolvedCatSlug;
    }
    if (tag.trim().length > 0) {
      params['tag'] = tag.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_custom_range_top_topics', params);
    if (!res.ok) {
      const emptyPage: FeedPageResult = new FeedPageResult();
      emptyPage.nextPage = safePage + 1;
      emptyPage.hasMore = false;
      return new ApiResult<FeedPageResult>(true, emptyPage, 200);
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
    const parsedPage: FeedPageResult = new FeedPageResult();
    parsedPage.nextPage = safePage + 1;
    parsedPage.hasMore = readBool(root, 'hasMore', false);
    for (let i = 0; i < rawTopics.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (rec !== null) {
        const t: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(rec);
        if (t.originalPoster !== null && t.originalPoster.avatarTemplate.length > 0) {
          DiscourseClient.cacheUserAvatar(t.originalPoster.username, t.originalPoster.avatarTemplate);
        }
        parsedPage.topics.push(t);
      }
    }
    if (DiscourseClient.customRangeTopCache.has(cacheKey)) {
      DiscourseClient.customRangeTopCache.delete(cacheKey);
    } else {
      while (DiscourseClient.customRangeTopCache.size >= DiscourseClient.MAX_CUSTOM_TOP_CACHE) {
        const eldest: string | undefined = DiscourseClient.customRangeTopCache.keys().next().value;
        if (eldest === undefined) {
          break;
        }
        DiscourseClient.customRangeTopCache.delete(eldest);
      }
    }
    DiscourseClient.customRangeTopCache.set(cacheKey, new CustomRangeTopCacheEntry(nowMs, parsedPage));
    return new ApiResult<FeedPageResult>(true, parsedPage, 200);
  }

  static async fetchPrivateMessages(
    username: string,
    box: PrivateMessageBoxKey,
    page: number
  ): Promise<ApiResult<FeedPageResult>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['box'] = box;
    params['page'] = Math.max(0, page);
    params['omitPageZero'] = true;
    params['background'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_private_messages', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<FeedPageResult>(res, '加载站内私信失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
    const pageResult: FeedPageResult = new FeedPageResult();
    pageResult.nextPage = page + 1;
    pageResult.hasMore = readBool(root, 'hasMore', false);
    const viewerLower: string = username.trim().toLowerCase();
    for (let i = 0; i < rawTopics.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (rec === null) {
        continue;
      }
      const ts: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(rec, true, viewerLower);
      pageResult.topics.push(ts);
    }
    return new ApiResult<FeedPageResult>(true, pageResult, res.status);
  }

  private static isUnauthenticated403(resp: BridgeHttpResponse): boolean {
    return DiscourseMappers.isUnauthenticated403(resp);
  }

  private static isWriteSessionLost(resp: BridgeHttpResponse): boolean {
    return DiscourseMappers.isWriteSessionLost(resp);
  }

  private static writeFailureResult<T>(resp: BridgeHttpResponse, fallbackMessage: string = ''): ApiResult<T> {
    return DiscourseMappers.writeFailureResult<T>(resp, fallbackMessage);
  }

  private static mapDiscourseBadge(rec: Record<string, Object>): GrantedBadgeItem | null {
    return DiscourseMappers.mapDiscourseBadge(rec);
  }

  private static mapDiscoursePostItem(rec: Record<string, Object>): PostItem {
    return DiscourseMappers.mapDiscoursePostItem(rec);
  }

  static async fetchTopicDetail(
    topicId: number,
    targetPostNumber: number = 0,
    onlyOpUsername: string = '',
    summaryFilter: boolean = false,
    trackVisit: boolean = true,
    isBackground: boolean = false
  ): Promise<ApiResult<TopicDetail>> {
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    if (targetPostNumber > 1) {
      params['targetPostNumber'] = targetPostNumber;
    }
    if (onlyOpUsername.trim().length > 0) {
      params['onlyOpUsername'] = onlyOpUsername.trim();
    }
    if (summaryFilter) {
      params['summaryFilter'] = true;
    }
    params['trackVisit'] = trackVisit;
    params['background'] = isBackground;
    params['alwaysSendTrackVisitParam'] = true;
    params['retryTransientWithoutTrack'] = true;

    const requestGeneration = ArkWebApiBridge.shared().getSessionGen();
    let res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_topic_detail', params);
    if (!isBackground && requestGeneration === ArkWebApiBridge.shared().getSessionGen() &&
      !res.ok && res.status === 404 && !res.isChallenge) {
      // 仅在浏览器 `_t` 真正缺失并成功从 SessionStore 回填时重放 1 次，避免已删帖连续触发双 404（对齐 v1.1.64 `fe86726`）
      const healedMissingT: boolean = await ArkWebApiBridge.shared().tryHealMissingSessionCookie();
      if (healedMissingT && requestGeneration === ArkWebApiBridge.shared().getSessionGen()) {
        res = await DiscourseClient.callDiscourse('fetch_topic_detail', params);
      }
    }
    if (!res.ok) {
      if ((res.status === 401 || res.status === 403) && res.isUnauthenticated) {
        return new ApiResult<TopicDetail>(false, null, res.status, '该话题需要登录后查看', false, true);
      }
      return DiscourseClient.discourseFailureToApiResult<TopicDetail>(res, '加载话题详情失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    if (root === null) {
      return new ApiResult<TopicDetail>(false, null, res.status, '帖子解析失败');
    }

    const detail: TopicDetail = new TopicDetail();
    detail.id = readNum(root, 'id', topicId);
    const rawFancyHtml: string = readStr(root, 'fancyTitle', '').trim();
    const rawFancy: string = stripHtmlToPlainText(rawFancyHtml).trim();
    const rawPlain: string = readStr(root, 'title', '').trim();
    detail.title = rawPlain.length > 0 ? rawPlain : rawFancy;
    detail.fancyTitle = rawFancyHtml;
    detail.slug = readStr(root, 'slug', '');
    detail.categoryId = readNum(root, 'categoryId', 0);
    const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(detail.categoryId);
    detail.categoryName = cachedCat !== undefined ? cachedCat.name : readStr(root, 'categoryName', '');
    detail.categoryColorHex = cachedCat !== undefined ? cachedCat.colorHex : readNonEmptyStr(root, 'categoryColorHex', '0088CC');
    detail.postsCount = readNum(root, 'postsCount', 0);
    detail.highestPostNumber = readNum(root, 'highestPostNumber', detail.postsCount);
    detail.lastReadPostNumber = readNum(root, 'lastReadPostNumber', 0);
    detail.views = readNum(root, 'views', 0);
    detail.likeCount = readNum(root, 'likeCount', 0);
    detail.closed = readBool(root, 'closed', false);
    detail.archived = readBool(root, 'archived', false);
    detail.hasSummary = readBool(root, 'hasSummary', false);
    detail.bookmarked = readBool(root, 'bookmarked', false);
    detail.archetype = readStr(root, 'archetype', '');
    detail.notificationLevel = readNum(root, 'notificationLevel', 1);
    detail.canInviteTo = readBool(root, 'canInviteTo', false);
    detail.canRemoveAllowedUsers = readBool(root, 'canRemoveAllowedUsers', false);
    detail.canEditTopic = readBool(root, 'canEdit', false);
    detail.acceptedAnswerPostNumber = readNum(root, 'acceptedAnswerPostNumber', 0);
    detail.hasAcceptedAnswer = readBool(root, 'hasAcceptedAnswer', false) || detail.acceptedAnswerPostNumber > 0;

    const createdByRec: Record<string, Object> | null = asRecord(root['createdBy']);
    if (createdByRec !== null) {
      detail.opUsername = readStr(createdByRec, 'username', '');
    }
    const members: Object[] = asArray(root['allowedUsers']);
    for (let i = 0; i < members.length; i++) {
      const name: string = readStr(asRecord(members[i]), 'username', '').trim();
      if (name.length > 0 && !detail.allowedUsers.includes(name)) {
        detail.allowedUsers.push(name);
      }
    }
    const rawTags: Object[] = asArray(root['tags']);
    for (let i = 0; i < rawTags.length; i++) {
      const tagStr: string = String(rawTags[i]).trim();
      if (tagStr.length > 0) {
        detail.tags.push(tagStr);
      }
    }
    const streamArr: Object[] = asArray(root['stream']);
    for (let i = 0; i < streamArr.length; i++) {
      const pid: number = Number(streamArr[i]);
      if (Number.isFinite(pid) && pid > 0) {
        detail.streamIds.push(pid);
      }
    }

    const rawPosts: Object[] = asArray(root['posts']);
    for (let i = 0; i < rawPosts.length; i++) {
      const pRec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (pRec !== null) {
        const mapped: PostItem = DiscourseClient.mapDiscoursePostItem(pRec);
        if (detail.opUsername.length === 0 && mapped.postNumber === 1) {
          detail.opUsername = mapped.username;
        }
        if (mapped.isAcceptedAnswer) {
          detail.hasAcceptedAnswer = true;
          if (detail.acceptedAnswerPostNumber <= 0) {
            detail.acceptedAnswerPostNumber = mapped.postNumber;
          }
        }
        detail.posts.push(mapped);
        if (detail.id > 0) {
          DiscourseClient.putSinglePostCache(detail.id, mapped);
        }
      }
    }

    const hasDetails: boolean = readBool(root, 'hasDetails', false);
    let createdAtIso: string = readStr(root, 'createdAt', '').trim();
    if (createdAtIso.length === 0) {
      for (let i = 0; i < detail.posts.length; i++) {
        if (detail.posts[i].postNumber === 1) {
          createdAtIso = detail.posts[i].createdAtIso.trim();
          break;
        }
      }
    }
    let lastPostedAtIso: string = readStr(root, 'lastPostedAt', '').trim();
    if (lastPostedAtIso.length === 0 && detail.posts.length > 0) {
      lastPostedAtIso = detail.posts[detail.posts.length - 1].createdAtIso.trim();
    }
    const participants: TopicMapParticipant[] = [];
    const rawParticipants: Object[] = asArray(root['participants']);
    for (let i = 0; i < rawParticipants.length; i++) {
      const pObj: Record<string, Object> | null = asRecord(rawParticipants[i]);
      const uname: string = readStr(pObj, 'username', '').trim();
      if (pObj === null || uname.length === 0) {
        continue;
      }
      const tp: TopicMapParticipant = new TopicMapParticipant();
      tp.userId = readNum(pObj, 'userId', readNum(pObj, 'id', 0));
      tp.username = uname;
      const dName: string = readStr(pObj, 'name', '').trim();
      tp.displayName = dName.length > 0 ? dName : uname;
      tp.avatarTemplate = readStr(pObj, 'avatarTemplate', '').trim();
      tp.postCount = Math.max(1, readNum(pObj, 'postCount', 1));
      if (tp.avatarTemplate.length > 0) {
        DiscourseClient.cacheUserAvatar(uname, tp.avatarTemplate);
      }
      participants.push(tp);
    }
    const links: TopicMapLink[] = [];
    const rawLinks: Object[] = asArray(root['links']);
    for (let i = 0; i < rawLinks.length; i++) {
      const lObj: Record<string, Object> | null = asRecord(rawLinks[i]);
      const rawUrl: string = readStr(lObj, 'url', '').trim();
      if (lObj === null || rawUrl.length === 0) {
        continue;
      }
      const link: TopicMapLink = new TopicMapLink();
      link.url = rawUrl;
      link.title = readStr(lObj, 'title', '');
      link.clicks = Math.max(0, readNum(lObj, 'clicks', 0));
      link.isInternal = readBool(lObj, 'internal', false);
      link.isAttachment = readBool(lObj, 'attachment', false);
      link.domain = readStr(lObj, 'domain', '').replace(/^www\./, '');
      links.push(link);
    }
    const participantCount: number = Math.max(readNum(root, 'participantCount', 0), participants.length);
    if (hasDetails || createdAtIso.length > 0 || lastPostedAtIso.length > 0 || participantCount > 0) {
      const info: TopicMapInfo = new TopicMapInfo();
      info.createdAtIso = createdAtIso;
      info.lastPostedAtIso = lastPostedAtIso;
      info.participantCount = participantCount;
      info.participants = participants;
      info.links = links;
      detail.topicMap = info;
    }

    detail.bookmarkId = readNum(root, 'topicBookmarkId', 0);
    detail.bookmarkName = readStr(root, 'topicBookmarkName', '');
    detail.bookmarkReminderAtIso = readStr(root, 'topicBookmarkReminderAt', '');
    if (detail.id > 0) {
      if (detail.bookmarked && detail.bookmarkId > 0) {
        DiscourseClient.putTopicBookmarkId(detail.id, detail.bookmarkId);
      } else if (!detail.bookmarked) {
        TopicBookmarkIdCache.removeTopic(detail.id);
      }
    }

    const relatedRaw: Object[] = asArray(root['relatedTopics']);
    for (let i = 0; i < relatedRaw.length && detail.relatedTopics.length < 8; i++) {
      const rRec: Record<string, Object> | null = asRecord(relatedRaw[i]);
      if (rRec !== null) {
        const rTopic: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(rRec);
        if (rTopic.id > 0 && rTopic.id !== detail.id) {
          detail.relatedTopics.push(rTopic);
        }
      }
    }
    const recommendedRaw: Object[] = asArray(root['recommendedTopics']);
    for (let i = 0; i < recommendedRaw.length && detail.recommendedTopics.length < 8; i++) {
      const recRec: Record<string, Object> | null = asRecord(recommendedRaw[i]);
      if (recRec !== null) {
        const recTopic: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(recRec);
        if (recTopic.id > 0 && recTopic.id !== detail.id) {
          detail.recommendedTopics.push(recTopic);
        }
      }
    }
    const suggestedRaw: Object[] = asArray(root['suggestedTopics']);
    for (let i = 0; i < suggestedRaw.length && detail.suggestedTopics.length < 8; i++) {
      const sRec: Record<string, Object> | null = asRecord(suggestedRaw[i]);
      if (sRec !== null) {
        const sTopic: TopicSummary = DiscourseClient.mapDiscourseTopicSummary(sRec);
        if (sTopic.id > 0 && sTopic.id !== detail.id) {
          detail.suggestedTopics.push(sTopic);
        }
      }
    }
    return new ApiResult<TopicDetail>(true, detail, res.status);
  }

  static async fetchTopicPostsByIds(topicId: number, postIds: number[]): Promise<ApiResult<PostItem[]>> {
    if (postIds.length === 0) {
      return new ApiResult<PostItem[]>(true, [], 200);
    }
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['postIds'] = postIds.slice(0, 20);
    params['background'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_posts_by_ids', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PostItem[]>(res, '加载更多楼层失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawPosts: Object[] = asArray(root !== null ? root['posts'] : null);
    const list: PostItem[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec !== null) {
        list.push(DiscourseClient.mapDiscoursePostItem(rec));
      }
    }
    return new ApiResult<PostItem[]>(true, list, res.status);
  }

  /**
   * 轻量增量拉取话题尾部新回复（经统一 Rust `fetch_new_topic_replies` 状态机）。
   */
  static async fetchNewTopicReplies(
    topicId: number,
    afterPostNumber: number,
    isBackground: boolean = true
  ): Promise<ApiResult<PostItem[]>> {
    if (topicId <= 0 || afterPostNumber < 0) {
      return new ApiResult<PostItem[]>(true, [], 200);
    }
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['afterPostNumber'] = afterPostNumber;
    params['clampAnchorMinOne'] = true;
    params['filterAfterFloor'] = true;
    params['sortAscending'] = true;
    params['background'] = isBackground;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_new_topic_replies', params);
    if (!res.ok) {
      if ((res.status === 401 || res.status === 403) && res.isUnauthenticated) {
        return new ApiResult<PostItem[]>(false, null, res.status, '该话题需要登录后查看', false, true);
      }
      return DiscourseClient.discourseFailureToApiResult<PostItem[]>(res, '加载新回复失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawPosts: Object[] = asArray(root !== null ? root['posts'] : null);
    const newer: PostItem[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec !== null) {
        newer.push(DiscourseClient.mapDiscoursePostItem(rec));
      }
    }
    return new ApiResult<PostItem[]>(true, newer, res.status);
  }

  static async fetchPostByNumber(topicId: number, postNumber: number): Promise<ApiResult<PostItem>> {
    const cached: PostItem | null = DiscourseClient.getCachedSinglePostByNumber(topicId, postNumber);
    if (cached !== null) {
      return new ApiResult<PostItem>(true, cached, 200);
    }
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['postNumber'] = postNumber;
    params['background'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_by_number', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PostItem>(res, '加载引用楼层失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, res.status, '楼层不存在');
    }
    const mapped: PostItem = DiscourseClient.mapDiscoursePostItem(postRec);
    if (mapped.topicId <= 0) {
      mapped.topicId = topicId;
    }
    DiscourseClient.putSinglePostCache(topicId, mapped);
    return new ApiResult<PostItem>(true, mapped, res.status);
  }

  /**
   * `LD-023` 平铺线性流向上原地展开父楼补查 & `LD-025` 主帖导出补查：
   * 优先命中 `singlePostByFloorCache`，未命中时经统一 Rust `fetch_post_by_number`（含 `streamIds` 兜底），429/挑战静默返回 `null`。
   */
  static async fetchSinglePostByNumber(
    topicId: number,
    postNumber: number,
    streamIds: number[] = []
  ): Promise<PostItem | null> {
    if (topicId <= 0 || postNumber <= 0) {
      return null;
    }
    const cached: PostItem | null = DiscourseClient.getCachedSinglePostByNumber(topicId, postNumber);
    if (cached !== null) {
      return cached;
    }
    const streamCandidateId: number = (postNumber - 1 >= 0 && postNumber - 1 < streamIds.length)
      ? streamIds[postNumber - 1]
      : 0;
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['postNumber'] = postNumber;
    params['background'] = true;
    if (streamCandidateId > 0) {
      params['fallbackPostId'] = streamCandidateId;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_by_number', params);
    if (!res.ok) {
      return null;
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    if (postRec === null) {
      return null;
    }
    const parsed: PostItem = DiscourseClient.mapDiscoursePostItem(postRec);
    if (parsed.topicId <= 0) {
      parsed.topicId = topicId;
    }
    DiscourseClient.putSinglePostCache(topicId, parsed);
    return parsed;
  }

  static async fetchPostReplies(postId: number, isBackground: boolean = false): Promise<ApiResult<PostItem[]>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['background'] = isBackground;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_replies', params);
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<PostItem[]>(false, null, res.status, '需要完成站点安全验证', !isBackground, false);
      }
      return DiscourseClient.discourseFailureToApiResult<PostItem[]>(res, '加载回复列表失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['replies'] : null);
    const list: PostItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec !== null) {
        list.push(DiscourseClient.mapDiscoursePostItem(rec));
      }
    }
    return new ApiResult<PostItem[]>(true, list, res.status);
  }

  private static mapDiscoursePoll(pr: Record<string, Object>): PollModel {
    return DiscourseMappers.mapDiscoursePoll(pr);
  }

  private static isPreSendLocalAbort(resp: BridgeHttpResponse): boolean {
    return DiscourseMappers.isPreSendLocalAbort(resp);
  }

  static async createReply(topicId: number, rawText: string, replyToPostNumber: number = 0): Promise<ApiResult<PostItem>> {
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['raw'] = rawText;
    if (replyToPostNumber > 0) {
      params['replyToPostNumber'] = replyToPostNumber;
    }
    params['requirePostNumber'] = true;
    params['referer'] = DiscourseClient.BASE_URL + '/t/' + topicId.toString();
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('create_reply', params);
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<PostItem>(false, null, res.status, '发送前需要完成安全验证', true, false);
      }
      return DiscourseClient.discourseFailureToApiResult<PostItem>(res, '未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (readBool(rec, 'enqueued', false)) {
      return new ApiResult<PostItem>(true, null, res.status, '内容已提交审核，通过后将显示');
    }
    const postRec: Record<string, Object> | null = asRecord(rec !== null ? rec['post'] : null);
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, res.status, '未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送');
    }
    const mapped: PostItem = DiscourseClient.mapDiscoursePostItem(postRec);
    if (mapped.topicId <= 0) {
      mapped.topicId = topicId;
    }
    if (mapped.replyToPostNumber <= 0 && replyToPostNumber > 0) {
      mapped.replyToPostNumber = replyToPostNumber;
    }
    mapped.isRead = true;
    return new ApiResult<PostItem>(true, mapped, res.status);
  }

  static async createTopic(
    title: string,
    rawText: string,
    categoryId: number,
    tags: string[],
    tagIds?: Record<string, number>
  ): Promise<ApiResult<number>> {
    const params: Record<string, Object> = {};
    params['title'] = title.trim();
    params['raw'] = rawText;
    params['categoryId'] = categoryId;
    params['tags'] = DiscourseClient.normalizeTagList(tags);
    if (tagIds !== undefined && Object.keys(tagIds).length > 0) {
      params['tagIds'] = tagIds as Object;
    }
    params['referer'] = DiscourseClient.BASE_URL + '/';
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('create_topic', params);
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<number>(false, null, res.status, '发布前需要完成安全验证', true, false);
      }
      return DiscourseClient.discourseFailureToApiResult<number>(res, '未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (readBool(rec, 'enqueued', false)) {
      return new ApiResult<number>(true, 0, res.status, '话题已提交审核，通过后将发布');
    }
    const createdTopicId: number = readPositiveNum(rec, 'topicId', 0);
    if (createdTopicId <= 0) {
      return new ApiResult<number>(false, null, res.status, '未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送');
    }
    return new ApiResult<number>(true, createdTopicId, res.status);
  }

  static async changePmMember(topicId: number, username: string, remove: boolean): Promise<ApiResult<boolean>> {
    const name: string = username.trim().replace(/^@/, '');
    if (topicId <= 0 || name.length === 0) {
      return new ApiResult<boolean>(false, null, 0, '请输入有效用户名');
    }
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['username'] = name;
    params['requireExplicitConfirmation'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse(
      remove ? 'remove_pm_user' : 'invite_pm_user',
      params
    );
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '成员变更未确认，请刷新私信核对');
  }

  static async createPrivateMessage(
    title: string,
    rawText: string,
    targetUsernames: string[]
  ): Promise<ApiResult<number>> {
    const params: Record<string, Object> = {};
    params['targetUsernames'] = targetUsernames.join(',');
    params['title'] = title.trim();
    params['raw'] = rawText;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('send_private_message', params);
    if (!res.ok) {
      if (res.status === 0 || res.status === 408 || res.status >= 500) {
        return new ApiResult<number>(false, null, res.status, '网络状态异常，私信是否已发送暂未确认，请先刷新私信核对', res.isChallenge, res.isUnauthenticated);
      }
      return DiscourseClient.discourseFailureToApiResult<number>(res, '发送私信失败，请检查内容后重试');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (readBool(rec, 'enqueued', false)) {
      return new ApiResult<number>(true, 0, res.status, '私信已提交审核，通过后将发送');
    }
    const createdTopicId: number = readPositiveNum(rec, 'topicId', 0);
    if (createdTopicId <= 0) {
      return new ApiResult<number>(false, null, res.status, '网络状态异常，私信是否已发送暂未确认，请先刷新私信核对');
    }
    return new ApiResult<number>(true, createdTopicId, res.status);
  }

  static async fetchPostById(postId: number, fromSearch: boolean = false): Promise<ApiResult<PostItem>> {
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const key: string = gen.toString() + '|' + postId.toString();
    const cached: PostItem | undefined = fromSearch ? DiscourseClient.searchPostCache.get(key) : undefined;
    if (cached !== undefined) {
      return new ApiResult<PostItem>(true, cached, 200);
    }
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['background'] = fromSearch;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_by_id', params);
    if (gen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<PostItem>(false, null, 0, '账号已切换');
    }
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<PostItem>(
          false,
          null,
          res.status,
          fromSearch ? '暂时无法解析楼层，请稍后重试' : '需要完成站点安全验证',
          !fromSearch,
          false
        );
      }
      return DiscourseClient.discourseFailureToApiResult<PostItem>(res, '加载帖子详情失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, res.status, '帖子不存在');
    }
    const item: PostItem = DiscourseClient.mapDiscoursePostItem(postRec);
    if (fromSearch && item.topicId > 0) {
      DiscourseClient.searchPostCache.put(key, item, 30000);
    }
    return new ApiResult<PostItem>(true, item, res.status);
  }

  static async fetchRawPostForEdit(
    postId: number,
    topicId: number = 0,
    postNumber: number = 0
  ): Promise<ApiResult<RawPostEditSnapshot>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    if (topicId > 0) {
      params['topicId'] = topicId;
    }
    if (postNumber > 0) {
      params['postNumber'] = postNumber;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_raw', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<RawPostEditSnapshot>(res, '无法读取原帖内容，请稍后重试');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const raw: string = readStr(rec, 'raw', '');
    if (raw.length === 0) {
      return new ApiResult<RawPostEditSnapshot>(false, null, res.status, '无法读取原帖内容，请稍后重试');
    }
    const resolvedPostNumber: number = readPositiveNum(rec, 'postNumber', postNumber);
    const resolvedTopicId: number = readPositiveNum(rec, 'topicId', topicId);
    return new ApiResult<RawPostEditSnapshot>(
      true,
      new RawPostEditSnapshot(raw, resolvedPostNumber, resolvedTopicId),
      res.status
    );
  }

  private static async executeDiscourseSpecFallback(spec: DiscourseHttpSpec): Promise<DiscourseHttpReply> {
    const headers: Map<string, string> = new Map<string, string>();
    const hKeys: string[] = Object.keys(spec.headers);
    let referer: string = '';
    let singleAttempt: boolean = false;
    let hasBgHeader: boolean = false;
    let hasContentType: boolean = false;
    for (let i = 0; i < hKeys.length; i++) {
      const k: string = hKeys[i];
      const v: string = spec.headers[k] ?? '';
      const lowK: string = k.toLowerCase();
      if (lowK === 'x-lindo-referer' || lowK === 'referer') {
        referer = v;
      } else if (lowK === 'x-lindo-single-attempt') {
        singleAttempt = v.trim() === '1';
      } else if (!lowK.startsWith('x-lindo-')) {
        if (lowK === 'discourse-background') {
          hasBgHeader = true;
        } else if (lowK === 'content-type') {
          hasContentType = true;
        }
        headers.set(k, v);
      }
    }
    if (spec.isBackground && !hasBgHeader) {
      headers.set('Discourse-Background', 'true');
    }
    let bodyStr: string = '';
    if (spec.jsonBody !== null && spec.jsonBody.length > 0) {
      bodyStr = spec.jsonBody;
      if (!hasContentType) {
        headers.set('Content-Type', 'application/json; charset=UTF-8');
      }
    } else if (spec.formEntries.length > 0) {
      const parts: string[] = [];
      for (let i = 0; i < spec.formEntries.length; i++) {
        parts.push(encodeURIComponent(spec.formEntries[i].key) + '=' + encodeURIComponent(spec.formEntries[i].value));
      }
      bodyStr = parts.join('&');
      if (!hasContentType) {
        headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
      }
    }
    const resp: BridgeHttpResponse = spec.method.toUpperCase() === 'GET'
      ? await DiscourseClient.executeReadHttp(
          spec.url,
          headers.size > 0 ? headers : undefined,
          spec.isBackground,
          referer,
          singleAttempt
        )
      : await ArkWebApiBridge.shared().executeHttp(
          spec.url,
          spec.method,
          headers.size > 0 ? headers : undefined,
          bodyStr,
          spec.isBackground,
          referer.length > 0 ? referer : undefined,
          singleAttempt ? { singleAttempt: true } : undefined
        );
    const isChallenge: boolean = resp.isCloudflareChallenge() || resp.isPausedChallengeRead;
    const isWriteMethod: boolean = spec.method.toUpperCase() !== 'GET';
    const isUnauth: boolean = !isChallenge && (
      resp.status === 401 ||
      (resp.status === 403 && resp.body.includes('not_logged_in')) ||
      (isWriteMethod && DiscourseClient.isWriteSessionLost(resp))
    );
    const rateLimitedMs: number = (resp.status === 429 && !resp.isPausedChallengeRead)
      ? NetworkPolicyEngine.serverRetryAfterMs(resp.retryAfter, resp.rateLimitReset, resp.body)
      : 0;
    return {
      status: resp.status,
      body: resp.body,
      isChallenge,
      isUnauthenticated: isUnauth,
      localCooldown: resp.isPausedChallengeRead,
      rateLimitedMs: rateLimitedMs > 0 ? rateLimitedMs : undefined,
      preSendAbort: isWriteMethod ? DiscourseClient.isPreSendLocalAbort(resp) : false,
      targetDispatched: isWriteMethod ? (resp.targetDispatched && resp.responseSource === 'target') : undefined,
    };
  }

  private static async callDiscourse(
    op: string,
    params: Record<string, Object> = {},
    fallbackExecutor?: (spec: DiscourseHttpSpec) => Promise<DiscourseHttpReply>
  ): Promise<DiscourseCallResult> {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    const isReadOp: boolean = LindoDiscourseClient.isReadOnlyOp(op, params);
    const isBgOp: boolean = params['background'] === true ||
      op === 'send_topic_timings' ||
      op === 'record_template_use' ||
      (op === 'save_cloud_draft' && params['background'] !== false) ||
      (op === 'fetch_cloud_draft_by_key' && params['background'] !== false);
    if (bridge.isSigningIn()) {
      return {
        ok: false,
        data: null,
        errorCode: 'signing_in',
        errorMessageZh: '正在登录切换账号，请稍后再试',
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    if (!bridge.isAppInForeground() && isBgOp && op !== 'send_topic_timings') {
      return {
        ok: false,
        data: null,
        errorCode: 'app_paused',
        errorMessageZh: '应用处于后台，已暂停非关键请求',
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    const entryGen: number = bridge.getSessionGen();
    const entryOwner: string = bridge.accountOwner().trim();
    const effectiveParams: Record<string, Object> = {};
    const keys: string[] = Object.keys(params);
    for (let i = 0; i < keys.length; i++) {
      effectiveParams[keys[i]] = params[keys[i]];
    }
    const isInteractiveSearchOp: boolean =
      op === 'search_community' || op === 'search_directory_users';
    if (isReadOp && (!isBgOp || isInteractiveSearchOp) &&
      params['forceRetry'] === undefined &&
      bridge.consumeForceRetryFlag(false)) {
      effectiveParams['forceRetry'] = true;
    }
    if (!isReadOp && params['expectedSession'] === undefined) {
      const hasResolvedOwner: boolean =
        entryOwner.length > 0 && entryOwner !== 'guest' && entryOwner !== 'linuxdo_user';
      if (hasResolvedOwner || bridge.hasAuthCookie()) {
        const expSession: Record<string, Object> = {};
        expSession['username'] = hasResolvedOwner ? entryOwner : '';
        expSession['generation'] = 0;
        expSession['hostGeneration'] = entryGen;
        effectiveParams['expectedSession'] = expSession;
      }
    }
    const res: DiscourseCallResult = await LindoDiscourseClient.call(
      op,
      effectiveParams,
      fallbackExecutor !== undefined
        ? fallbackExecutor
        : (spec: DiscourseHttpSpec) => DiscourseClient.executeDiscourseSpecFallback(spec)
    );
    if (
      !res.ok &&
      (!isBgOp || isInteractiveSearchOp) &&
      res.errorCode !== 'aborted' &&
      res.errorCode !== 'app_paused' &&
      res.errorCode !== 'stale_session'
    ) {
      DiagnosticLogger.warn(
        'NETWORK',
        'DiscourseCall',
        'op=' + op +
          ' status=' + res.status.toString() +
          ' code=' + res.errorCode +
          (res.isChallenge ? ' challenge=true' : '') +
          (res.isUnauthenticated ? ' unauth=true' : '') +
          (res.rateLimitedMs !== undefined && res.rateLimitedMs > 0 ? (' retryMs=' + res.rateLimitedMs.toString()) : '')
      );
    }
    if (bridge.getSessionGen() !== entryGen || bridge.isSigningIn()) {
      // Never turn an already-committed write (`res.ok`) into a fake failure that prompts reposting.
      if (!isReadOp && res.ok) {
        return res;
      }
      return {
        ok: false,
        data: null,
        errorCode: 'stale_session',
        errorMessageZh: isReadOp
          ? '登录状态已变化'
          : '账号已切换，提交结果暂未确认，请先刷新核对后再操作',
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    return res;
  }

  private static discourseFailureToApiResult<T>(res: DiscourseCallResult, fallbackMsg: string = '请求失败，请稍后重试'): ApiResult<T> {
    return DiscourseMappers.discourseFailureToApiResult<T>(res, fallbackMsg);
  }

  static async editTopicMeta(
    topicId: number,
    title: string,
    categoryId: number,
    tags: string[],
    tagIds?: Record<string, number>
  ): Promise<ApiResult<boolean>> {
    const cleanTags: string[] = DiscourseClient.normalizeTagList(tags);
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['title'] = title.trim();
    params['includeCategoryAndTags'] = categoryId > 0;
    if (categoryId > 0) {
      params['categoryId'] = categoryId;
      params['tags'] = cleanTags as Object;
      if (tagIds !== undefined && Object.keys(tagIds).length > 0) {
        params['tagIds'] = tagIds as Object;
      }
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('update_topic_metadata', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '更新话题失败，请稍后重试');
  }

  static async editPost(postId: number, rawText: string, editReason: string): Promise<ApiResult<PostItem>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['raw'] = rawText;
    params['editReason'] = editReason;
    params['includeEmptyEditReason'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('update_post', params);
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<PostItem>(false, null, res.status, '编辑前需要完成安全验证', true, false);
      }
      return DiscourseClient.discourseFailureToApiResult<PostItem>(res, '编辑结果未确认，请核对原帖');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const postRec: Record<string, Object> | null = asRecord(rec !== null ? rec['post'] : null);
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, res.status, '编辑结果未确认，请核对原帖');
    }
    return new ApiResult<PostItem>(true, DiscourseClient.mapDiscoursePostItem(postRec), res.status);
  }

  static async deletePost(postId: number): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('delete_post', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '删除帖子失败，请稍后重试');
  }

  static async uploadMediaBytes(
    fileName: string,
    mimeType: string,
    bytes: Uint8Array,
    uploadType: string = 'composer',
    controller?: MarkdownUploadController
  ): Promise<ApiResult<UploadMediaResult>> {
    if (bytes.length === 0) {
      return new ApiResult<UploadMediaResult>(false, null, 0, '无法上传空文件');
    }
    const b64: string = DiscourseClient.base64Helper.encodeToStringSync(bytes);
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().uploadMultipartBase64(
      fileName,
      mimeType,
      b64,
      uploadType,
      controller
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, '上传前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return DiscourseClient.writeFailureResult<UploadMediaResult>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, '上传响应异常');
    }
    const shortUrl: string = readStr(root, 'short_url', '').trim();
    const shortPath: string = readStr(root, 'short_path', '').trim();
    const rawUrl: string = readStr(root, 'url', '').trim();
    let resolvedUrl: string = '';
    if (rawUrl.length > 0 && !rawUrl.toLowerCase().startsWith('upload://')) {
      resolvedUrl = rawUrl;
    } else if (shortPath.startsWith('/')) {
      resolvedUrl = shortPath;
    } else if (shortUrl.toLowerCase().startsWith('upload://')) {
      const token: string = shortUrl.slice('upload://'.length).replace(/^\/+/, '');
      resolvedUrl = token.length > 0 ? ('/uploads/short-url/' + token) : '';
    } else {
      resolvedUrl = rawUrl.length > 0 ? rawUrl : shortUrl;
    }
    const targetShort: string = shortUrl.length > 0 ? shortUrl : resolvedUrl;
    if (targetShort.length === 0) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, '上传响应缺少有效链接');
    }
    const out: UploadMediaResult = new UploadMediaResult();
    out.uploadId = readNum(root, 'id', 0);
    out.shortUrl = targetShort;
    out.url = resolvedUrl.length > 0 ? resolvedUrl : targetShort;
    out.originalFilename = readNonEmptyStr(root, 'original_filename', fileName);
    out.width = readNum(root, 'width', 0);
    out.height = readNum(root, 'height', 0);
    out.humanFilesize = readStr(root, 'human_filesize', '');
    return new ApiResult<UploadMediaResult>(true, out, resp.status);
  }

  /**
   * 1:1 对齐 Android v1.1.62 `sendDiagnosticReport`：
   * 创建/获取与作者 `@jedilus` 的一对一 DirectMessage 聊天频道，将脱敏日志作为 `.txt` 附件上传并发送，返回确认后的 `channelId`。
   */
  static async sendDiagnosticReportToAuthor(
    expectedUsername: string,
    expectedSessionGen: number,
    fileName: string,
    reportText: string
  ): Promise<ApiResult<number>> {
    const cleanSender: string = expectedUsername.trim().toLowerCase();
    if (cleanSender.length === 0 || cleanSender === 'linuxdo_user') {
      return new ApiResult<number>(false, null, 401, '已导出，登录状态异常，请重新登录后再发送', false, true);
    }
    const ensureSameSender = (): boolean => {
      return expectedSessionGen === ArkWebApiBridge.shared().getSessionGen() &&
        !ArkWebApiBridge.shared().isSigningIn() &&
        ArkWebApiBridge.shared().hasAuthCookie();
    };
    if (!ensureSameSender()) {
      return new ApiResult<number>(false, null, 401, '已导出，账号已切换', false, true);
    }
    const author: string = DiscourseClient.AUTHOR_FEEDBACK_USERNAME;
    const dmResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/api/direct-message-channels',
      'POST',
      undefined,
      encodeURIComponent('target_usernames[]') + '=' + encodeURIComponent(author)
    );
    if (!ensureSameSender()) {
      return new ApiResult<number>(false, null, 401, '已导出，账号已切换', false, true);
    }
    if (dmResp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, dmResp.status, '已导出，需完成站点验证后再发送', true, false);
    }
    if (dmResp.status === 429) {
      return new ApiResult<number>(false, null, 429, '已导出，请求较频繁，未发送');
    }
    if (DiscourseClient.isWriteSessionLost(dmResp)) {
      return new ApiResult<number>(false, null, dmResp.status, '已导出，登录状态异常，请重新登录后再发送', false, true);
    }
    if (dmResp.status < 200 || dmResp.status >= 300) {
      return new ApiResult<number>(false, null, dmResp.status, '已导出，未发送');
    }
    const dmRoot: Record<string, Object> | null = DiscourseClient.parseJsonObject(dmResp.body);
    const channelObj: Record<string, Object> | null = asRecord(dmRoot !== null ? dmRoot['channel'] : null);
    const channelId: number = readNum(channelObj, 'id', 0);
    const chatableType: string = readStr(channelObj, 'chatable_type', '');
    const chatableObj: Record<string, Object> | null = asRecord(channelObj !== null ? channelObj['chatable'] : null);
    const isGroup: boolean = readBool(chatableObj, 'group', true);
    const usersArr: Object[] = asArray(chatableObj !== null ? chatableObj['users'] : null);
    const peerObj: Record<string, Object> | null = usersArr.length === 1 ? asRecord(usersArr[0]) : null;
    const peerName: string = readStr(peerObj, 'username', '').trim().toLowerCase();
    if (channelId <= 0 || chatableType !== 'DirectMessage' || isGroup || peerName !== author.toLowerCase()) {
      return new ApiResult<number>(false, null, dmResp.status, '已导出，未发送');
    }
    const txtName: string = fileName.endsWith('.log')
      ? (fileName.slice(0, fileName.length - 4) + '.txt')
      : (fileName.endsWith('.txt') ? fileName : (fileName + '.txt'));
    const encoder: util.TextEncoder = new util.TextEncoder();
    const txtBytes: Uint8Array = encoder.encodeInto(reportText);
    const upRes: ApiResult<UploadMediaResult> = await DiscourseClient.uploadMediaBytes(
      txtName,
      'text/plain',
      txtBytes,
      'chat-composer'
    );
    if (!ensureSameSender()) {
      return new ApiResult<number>(false, null, 401, '已导出，账号已切换', false, true);
    }
    if (!upRes.ok || upRes.data === null || upRes.data.uploadId <= 0) {
      if (upRes.challengeRequired) {
        return new ApiResult<number>(false, null, upRes.status, '已导出，需完成站点验证后再发送', true, false);
      }
      if (upRes.status === 429) {
        return new ApiResult<number>(false, null, 429, '已导出，请求较频繁，未发送');
      }
      if (upRes.authRequired || upRes.errorMessage.includes('登录')) {
        return new ApiResult<number>(false, null, upRes.status, '已导出，登录状态异常，请重新登录后再发送', false, true);
      }
      return new ApiResult<number>(false, null, upRes.status, '已导出，附件上传失败，未发送');
    }
    const chatReferer: string = DiscourseClient.BASE_URL + '/chat/c/-/' + channelId.toString();
    const msgHeaders: Map<string, string> = new Map<string, string>();
    msgHeaders.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const msgBody: string =
      'message=' + encodeURIComponent('Lindo 诊断日志') +
      '&' + encodeURIComponent('upload_ids[]') + '=' + encodeURIComponent(upRes.data.uploadId.toString());
    const msgResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/' + channelId.toString() + '.json',
      'POST',
      msgHeaders,
      msgBody,
      false,
      chatReferer
    );
    if (msgResp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, msgResp.status, '已导出，需完成站点验证后再发送', true, false);
    }
    if (msgResp.status === 429) {
      return new ApiResult<number>(false, null, 429, '已导出，请求较频繁，未发送');
    }
    if (DiscourseClient.isWriteSessionLost(msgResp)) {
      return new ApiResult<number>(false, null, msgResp.status, '已导出，登录状态异常，请重新登录后再发送', false, true);
    }
    const msgRoot: Record<string, Object> | null = DiscourseClient.parseJsonObject(msgResp.body);
    const msgId: number = readNum(msgRoot, 'message_id', 0);
    if (msgResp.status < 200 || msgResp.status >= 300 || msgId <= 0) {
      return new ApiResult<number>(false, null, msgResp.status, '已导出，发送未确认，请查看聊天');
    }
    return new ApiResult<number>(true, channelId, msgResp.status);
  }

  static async togglePostLike(postId: number, currentlyLiked: boolean): Promise<ApiResult<boolean>> {
    const generation: number = ArkWebApiBridge.shared().getSessionGen();
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['currentlyLiked'] = currentlyLiked;
    params['reconcileOnAmbiguous2xx'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse(
      'toggle_core_post_like',
      params,
      async (spec: DiscourseHttpSpec): Promise<DiscourseHttpReply> => {
        if (generation !== ArkWebApiBridge.shared().getSessionGen()) {
          return { status: 0, body: '[BRIDGE_DIAG:account_changed]', targetDispatched: false };
        }
        if (spec.operationTag === 'reconcile_post_reaction' && !ArkWebApiBridge.shared().hasAuthCookie()) {
          return { status: 0, body: '', targetDispatched: false };
        }
        return DiscourseClient.executeDiscourseSpecFallback(spec);
      }
    );
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<boolean>(res, '未能确认表态结果，请刷新后核对');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return new ApiResult<boolean>(true, readBool(rec, 'reacted', !currentlyLiked), res.status);
  }

  private static readonly pendingReactions: Set<string> = new Set<string>();

  // 同一楼层可能同时出现在主列表和楼中楼。接口是切换操作，不能并发写两次或重复应用回执。
  // null 表示已忽略重复点击或旧账号回执，调用方保持当前界面。
  static async toggleReaction(postId: number, reactionId: string, currentlyReacted: boolean): Promise<ApiResult<boolean> | null> {
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const key: string = gen.toString() + '|' + postId.toString();
    if (DiscourseClient.pendingReactions.has(key)) {
      return null;
    }
    DiscourseClient.pendingReactions.add(key);
    try {
      const result = await DiscourseClient.submitReaction(postId, reactionId, currentlyReacted, gen);
      return gen === ArkWebApiBridge.shared().getSessionGen() ? result : null;
    } catch (_err) {
      return gen === ArkWebApiBridge.shared().getSessionGen()
        ? new ApiResult<boolean>(false, null, 0, '表态未成功，请稍后重试') : null;
    } finally {
      DiscourseClient.pendingReactions.delete(key);
    }
  }

  private static async submitReaction(postId: number, reactionId: string, currentlyReacted: boolean, gen: number): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['reactionId'] = reactionId;
    params['currentlyReacted'] = currentlyReacted;
    params['allowCoreLikeFallback'] = true;
    params['reconcileOnAmbiguous2xx'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse(
      'toggle_post_reaction',
      params,
      async (spec: DiscourseHttpSpec): Promise<DiscourseHttpReply> => {
        if (gen !== ArkWebApiBridge.shared().getSessionGen()) {
          return { status: 0, body: '[BRIDGE_DIAG:account_changed]', targetDispatched: false };
        }
        if (spec.operationTag === 'reconcile_post_reaction' && !ArkWebApiBridge.shared().hasAuthCookie()) {
          return { status: 0, body: '', targetDispatched: false };
        }
        return DiscourseClient.executeDiscourseSpecFallback(spec);
      }
    );
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<boolean>(res, '未能确认表态结果，请刷新后核对');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return new ApiResult<boolean>(true, readBool(rec, 'reacted', !currentlyReacted), res.status);
  }

  static async toggleTopicBookmark(
    topicId: number,
    currentlyBookmarked: boolean,
    firstPostId: number = 0,
    existingBookmarkId: number = 0
  ): Promise<ApiResult<boolean>> {
    if (!currentlyBookmarked) {
      const params: Record<string, Object> = {};
      params['bookmarkableId'] = firstPostId > 0 ? firstPostId : topicId;
      params['bookmarkableType'] = firstPostId > 0 ? 'Post' : 'Topic';
      params['autoDeletePreference'] = 0;
      const saveRes: DiscourseCallResult = await DiscourseClient.callDiscourse('save_bookmark', params);
      if (saveRes.ok) {
        const rec: Record<string, Object> | null = asRecord(saveRes.data);
        const createdId: number = readPositiveNum(rec, 'id', 0);
        if (createdId > 0) {
          DiscourseClient.putTopicBookmarkId(topicId, createdId);
        }
        return new ApiResult<boolean>(true, true, saveRes.status);
      }
      return DiscourseClient.discourseFailureToApiResult<boolean>(saveRes, '收藏失败');
    }

    const targetBookmarkId: number = existingBookmarkId > 0
      ? existingBookmarkId
      : DiscourseClient.getCachedTopicBookmarkId(topicId);
    if (targetBookmarkId > 0) {
      const delParams: Record<string, Object> = {};
      delParams['bookmarkId'] = targetBookmarkId;
      const delRes: DiscourseCallResult = await DiscourseClient.callDiscourse('delete_bookmark', delParams);
      if (delRes.ok) {
        TopicBookmarkIdCache.removeTopic(topicId);
        return new ApiResult<boolean>(true, false, delRes.status);
      }
      if (delRes.status !== 404) {
        return DiscourseClient.discourseFailureToApiResult<boolean>(delRes, '删除书签失败');
      }
    }
    const rmParams: Record<string, Object> = {};
    rmParams['topicId'] = topicId;
    const rmRes: DiscourseCallResult = await DiscourseClient.callDiscourse('remove_topic_bookmarks', rmParams);
    if (rmRes.ok) {
      TopicBookmarkIdCache.removeTopic(topicId);
      return new ApiResult<boolean>(true, false, rmRes.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(rmRes, '取消话题收藏失败');
  }

  static async togglePostBookmark(postId: number, existingBookmarkId: number): Promise<ApiResult<number>> {
    if (existingBookmarkId > 0) {
      const delParams: Record<string, Object> = {};
      delParams['bookmarkId'] = existingBookmarkId;
      const delRes: DiscourseCallResult = await DiscourseClient.callDiscourse('delete_bookmark', delParams);
      if (delRes.ok) {
        DiscourseClient.removeTopicBookmarkIdByBookmarkId(existingBookmarkId);
        return new ApiResult<number>(true, 0, delRes.status);
      }
      return DiscourseClient.discourseFailureToApiResult<number>(delRes, '删除书签失败');
    }
    const saveParams: Record<string, Object> = {};
    saveParams['bookmarkableId'] = postId;
    saveParams['bookmarkableType'] = 'Post';
    saveParams['autoDeletePreference'] = 0;
    const saveRes: DiscourseCallResult = await DiscourseClient.callDiscourse('save_bookmark', saveParams);
    if (saveRes.ok) {
      const rec: Record<string, Object> | null = asRecord(saveRes.data);
      const bid: number = readPositiveNum(rec, 'id', 0);
      return new ApiResult<number>(true, bid, saveRes.status);
    }
    return DiscourseClient.discourseFailureToApiResult<number>(saveRes, '收藏失败');
  }

  static async setTopicNotificationLevel(topicId: number, level: number): Promise<ApiResult<number>> {
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['level'] = level;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('set_topic_notification_level', params);
    if (res.ok) {
      return new ApiResult<number>(true, level, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<number>(res, '更新话题通知级别失败');
  }

  static async archivePrivateMessage(topicId: number, archived: boolean = true): Promise<ApiResult<boolean>> {
    if (topicId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效私信话题');
    }
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['archived'] = archived;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('archive_private_message', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, archived, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '私信归档失败');
  }

  static async fetchTopicAiSummary(topicId: number): Promise<ApiResult<string>> {
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['allowGenerate'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_topic_ai_summary', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<string>(res, '加载 AI 摘要失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const text: string = readStr(rec, 'summary', '').trim();
    if (text.length === 0) {
      return new ApiResult<string>(false, null, res.status, '暂未生成 AI 摘要');
    }
    return new ApiResult<string>(true, text, res.status);
  }

  static async votePoll(postId: number, pollName: string, optionIds: string[]): Promise<ApiResult<PollModel>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['pollName'] = pollName;
    params['options'] = optionIds;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('vote_in_poll', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PollModel>(res, '投票失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const pollRec: Record<string, Object> | null = asRecord(rec !== null ? rec['poll'] : null);
    if (pollRec === null) {
      return new ApiResult<PollModel>(false, null, res.status, '投票响应异常');
    }
    return new ApiResult<PollModel>(true, DiscourseClient.mapDiscoursePoll(pollRec), res.status);
  }

  static async removePollVote(postId: number, pollName: string): Promise<ApiResult<PollModel>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['pollName'] = pollName;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('remove_poll_vote', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PollModel>(res, '撤回投票失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const pollRec: Record<string, Object> | null = asRecord(rec !== null ? rec['poll'] : null);
    if (pollRec === null) {
      return new ApiResult<PollModel>(false, null, res.status, '撤回投票响应异常');
    }
    return new ApiResult<PollModel>(true, DiscourseClient.mapDiscoursePoll(pollRec), res.status);
  }

  static async fetchPollVoters(
    postId: number,
    pollName: string,
    optionId: string,
    page: number = 1
  ): Promise<ApiResult<ReactionUserEntry[]>> {
    if (postId <= 0 || pollName.trim().length === 0 || optionId.trim().length === 0) {
      return new ApiResult<ReactionUserEntry[]>(true, [], 200);
    }
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['pollName'] = pollName.trim();
    params['optionId'] = optionId.trim();
    params['page'] = Math.max(1, page);
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_poll_voters', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<ReactionUserEntry[]>(res, '加载投票成员失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawArr: Object[] = asArray(root !== null ? root['voters'] : null);
    const out: ReactionUserEntry[] = [];
    for (let i = 0; i < rawArr.length; i++) {
      const uRec: Record<string, Object> | null = asRecord(rawArr[i]);
      const uname: string = readStr(uRec, 'username', '').trim();
      if (uname.length > 0) {
        const entry: ReactionUserEntry = new ReactionUserEntry();
        entry.username = uname;
        entry.name = readStr(uRec, 'name', '');
        entry.avatarTemplate = readStr(uRec, 'avatarTemplate', '');
        out.push(entry);
      }
    }
    return new ApiResult<ReactionUserEntry[]>(true, out, res.status);
  }

  static async sendTopicTimingsWithResult(
    topicId: number,
    topicTimeMs: number,
    timings: Map<number, number>,
    owner: string = ArkWebApiBridge.shared().accountOwner(),
    ownerGeneration: number = ArkWebApiBridge.shared().getSessionGen()
  ): Promise<TimingsSendResult> {
    if (topicId <= 0 || timings.size === 0 || topicTimeMs <= 0) {
      return {
        ok: true,
        rateLimited: false,
        challengeRequired: false,
        retryAfterMs: 0,
        transientError: false
      };
    }
    if (!ArkWebApiBridge.shared().hasAuthCookie()) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: false,
        retryAfterMs: 0,
        transientError: false,
        status: 401,
        unauthenticated: true
      };
    }
    const now: number = Date.now();
    if (DiscourseClient.getCfBlockUntilMs() > now) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: true,
        retryAfterMs: 0,
        transientError: false,
        status: 403
      };
    }
    const rateLimitUntil: number = DiscourseClient.getServerRateLimitUntilMs();
    if (rateLimitUntil > now) {
      return {
        ok: false,
        rateLimited: true,
        challengeRequired: false,
        retryAfterMs: Math.max(1000, rateLimitUntil - now),
        transientError: false
      };
    }
    const timingsObj: Record<string, Object> = {};
    let validCount: number = 0;
    let maxReportedFloor: number = 0;
    timings.forEach((ms: number, postNumber: number) => {
      if (postNumber <= 0 || ms <= 0 || !Number.isFinite(ms)) {
        return;
      }
      if (postNumber > maxReportedFloor && ms >= 1000) {
        maxReportedFloor = postNumber;
      }
      timingsObj[postNumber.toString()] = Math.min(360000, Math.round(ms));
      validCount += 1;
    });
    if (validCount === 0) {
      return { ok: false, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false };
    }
    const allowDispatch = (): boolean => ArkWebApiBridge.shared().matchesAccount(owner, ownerGeneration) &&
      ArkWebApiBridge.shared().hasAuthCookie();
    if (!allowDispatch()) {
      return { ok: false, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false };
    }
    const timingParams: Record<string, Object> = {};
    timingParams['topicId'] = topicId;
    timingParams['topicTimeMs'] = Math.round(topicTimeMs);
    timingParams['timings'] = timingsObj;
    timingParams['isPresent'] = ArkWebApiBridge.shared().isUserPresent();
    timingParams['includePresentHeader'] = true;
    timingParams['background'] = true;
    const timingCall: DiscourseCallResult = await DiscourseClient.callDiscourse('send_topic_timings', timingParams);
    if (!timingCall.ok) {
      if (timingCall.localCooldown === true ||
        timingCall.errorCode === 'local_cooldown' ||
        timingCall.errorCode === 'app_paused') {
        return {
          ok: false,
          rateLimited: false,
          challengeRequired: false,
          locallyDeferred: true,
          retryAfterMs: timingCall.rateLimitedMs !== undefined ? timingCall.rateLimitedMs : 5000,
          transientError: false,
          status: timingCall.status
        };
      }
      if (timingCall.isChallenge) {
        DiagnosticLogger.warn('NETWORK', 'Timings', 'Deferred POST /topics/timings status=' + timingCall.status.toString());
        return {
          ok: false,
          rateLimited: false,
          challengeRequired: true,
          retryAfterMs: 0,
          transientError: false,
          status: timingCall.status
        };
      }
      if (timingCall.status === 429) {
        DiagnosticLogger.warn('NETWORK', 'Timings', 'Deferred POST /topics/timings status=429');
        return {
          ok: false,
          rateLimited: true,
          challengeRequired: false,
          retryAfterMs: timingCall.rateLimitedMs !== undefined ? timingCall.rateLimitedMs : 0,
          transientError: false,
          status: 429
        };
      }
      const isCallUnauth: boolean = timingCall.isUnauthenticated === true || timingCall.errorCode === 'unauthenticated';
      const isTransientErr: boolean = !isCallUnauth &&
        timingCall.errorCode !== 'stale_session' &&
        timingCall.errorCode !== 'signing_in' &&
        timingCall.errorCode !== 'aborted' &&
        (timingCall.status === 0 || timingCall.status === 408 ||
          (timingCall.status >= 500 && timingCall.status <= 599));
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: false,
        retryAfterMs: 0,
        transientError: isTransientErr,
        status: timingCall.status,
        unauthenticated: isCallUnauth
      };
    }
    const outcomeRec: Record<string, Object> | null = asRecord(timingCall.data);
    const outStatus: number = readNum(outcomeRec, 'status', 0);
    const outLocalDeferred: boolean =
      readBool(outcomeRec, 'locallyDeferred', false) || readBool(outcomeRec, 'localCooldown', false);
    const outChallenge: boolean = readBool(outcomeRec, 'isChallenge', false);
    const outRateLimited: boolean = readBool(outcomeRec, 'isRateLimited', false) || outStatus === 429;
    const outUnauthenticated: boolean = readBool(outcomeRec, 'isUnauthenticated', false);
    const outRetryMs: number = readNum(outcomeRec, 'retryAfterMs', 0);
    const outOk: boolean = readBool(outcomeRec, 'ok', false);
    const outTransient: boolean = !outUnauthenticated && readBool(outcomeRec, 'transientError', false);
    const outCfRay: string = readStr(outcomeRec, 'cfRay', '');
    const outCfMitigated: string = readStr(outcomeRec, 'cfMitigated', '');
    const outContentType: string = readStr(outcomeRec, 'contentType', '');
    if (outLocalDeferred && !outUnauthenticated) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: false,
        locallyDeferred: true,
        retryAfterMs: outRetryMs,
        transientError: false,
        status: outStatus
      };
    }
    const diagExtra: string =
      (outCfRay.length > 0 ? ' cfRay=' + outCfRay : '') +
      (outCfMitigated.length > 0 ? ' cfMit=' + outCfMitigated : '') +
      (outContentType.length > 0 ? ' ct=' + outContentType : '');
    if (outStatus === 429 || outChallenge) {
      DiagnosticLogger.warn(
        'NETWORK',
        'Timings',
        'Deferred POST /topics/timings status=' + outStatus.toString() + diagExtra
      );
    }
    if (outChallenge) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: true,
        retryAfterMs: 0,
        transientError: false,
        status: outStatus,
        cfRay: outCfRay.length > 0 ? outCfRay : undefined,
        cfMitigated: outCfMitigated.length > 0 ? outCfMitigated : undefined,
        contentType: outContentType.length > 0 ? outContentType : undefined
      };
    }
    if (outRateLimited) {
      return {
        ok: false,
        rateLimited: true,
        challengeRequired: false,
        retryAfterMs: outRetryMs,
        transientError: false,
        status: outStatus,
        cfRay: outCfRay.length > 0 ? outCfRay : undefined,
        cfMitigated: outCfMitigated.length > 0 ? outCfMitigated : undefined,
        contentType: outContentType.length > 0 ? outContentType : undefined
      };
    }
    // A successful CSRF preflight, HTML sign-in page or a late reply from another owner is not a timings receipt.
    const confirmed: boolean = ownerGeneration === ArkWebApiBridge.shared().getSessionGen() && outOk;
    const summary: string = 'POST /topics/timings status=' + outStatus.toString() +
      ' floors=' + validCount.toString() + ' activeMs=' + Math.round(topicTimeMs).toString() + diagExtra;
    if (confirmed) {
      DiagnosticLogger.info('NETWORK', 'Timings', summary);
      if (maxReportedFloor > 0 && DiscourseClient.topicReadFloorListener !== null) {
        DiscourseClient.topicReadFloorListener(topicId, maxReportedFloor);
      }
      return {
        ok: true,
        rateLimited: false,
        challengeRequired: false,
        retryAfterMs: 0,
        transientError: false,
        status: outStatus
      };
    }
    DiagnosticLogger.warn('NETWORK', 'Timings', 'Unconfirmed ' + summary);
    return {
      ok: false,
      rateLimited: false,
      challengeRequired: false,
      retryAfterMs: 0,
      transientError: outTransient,
      status: outStatus,
      unauthenticated: outUnauthenticated
    };
  }

  private static normalizeNotificationsLoadMoreUrl(raw: string): string {
    return NotificationService.normalizeLoadMoreUrl(raw);
  }

  static fetchNotificationsPage(
    nextPageUrl: string = '',
    isBackground: boolean = false
  ): Promise<ApiResult<NotificationPageResult>> {
    return NotificationService.fetchPage(nextPageUrl, isBackground, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static markNotificationRead(notificationId: number, isBackground: boolean = false): Promise<ApiResult<boolean>> {
    return NotificationService.markRead(notificationId, isBackground, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static markAllNotificationsRead(): Promise<ApiResult<boolean>> {
    return NotificationService.markAllRead((op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static searchTopics(query: string): Promise<ApiResult<TopicSummary[]>> {
    return SearchService.searchTopics(query, DiscourseClient.categoryCache, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static searchFullSite(query: string, page: number = 1): Promise<ApiResult<GlobalSearchBundle>> {
    return SearchService.searchFullSite(query, page, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static searchMentionUsers(term: string): Promise<TopicUser[]> {
    return SearchService.searchMentionUsers(term, (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static canCreateTag(): Promise<boolean> {
    return SearchService.canCreateTag((op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params));
  }

  static searchTags(query: string, categoryId: number, selectedTags: string[] = [],
    browse: boolean = false, selectedTagIds?: Record<string, number>): Promise<TagChoices | null> {
    return SearchService.searchTags(
      query,
      categoryId,
      selectedTags,
      browse,
      (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params),
      selectedTagIds
    );
  }

  static async fetchPublicUserCard(username: string, _viewerUsername: string = ''): Promise<ApiResult<PublicUserCardModel>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['includeSummary'] = true;
    params['fallbackCardOnError'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_public_user_profile', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PublicUserCardModel>(res, '未找到用户资料');
    }
    const data: Record<string, Object> | null = asRecord(res.data);
    if (data === null) {
      return new ApiResult<PublicUserCardModel>(false, null, res.status, '未找到用户资料');
    }
    const card: PublicUserCardModel = new PublicUserCardModel();
    card.id = readNum(data, 'id', 0);
    card.username = readNonEmptyStr(data, 'username', username);
    card.name = readStr(data, 'rawName', '');
    card.avatarTemplate = readStr(data, 'avatarTemplate', '');
    card.animatedAvatar = readStr(data, 'animatedAvatar', '');
    const flairObj: Record<string, Object> | null = asRecord(data['flair']);
    card.flairUrl = readStr(flairObj, 'url', '');
    card.primaryGroupName = readStr(data, 'primaryGroupName', '');
    const tlVal: Object | undefined = data['trustLevel'];
    card.trustLevel = typeof tlVal === 'number' && Number.isFinite(tlVal) ? tlVal : -1;
    card.canChatUser = readBool(data, 'canChatUser', true);
    card.title = readStr(data, 'title', '');
    const statusObj: Record<string, Object> | null = asRecord(data['status']);
    card.statusEmoji = readNonEmptyStr(data, 'statusEmoji', readStr(statusObj, 'emoji', ''));
    card.statusDescription = readNonEmptyStr(data, 'statusDescription', readStr(statusObj, 'description', ''));
    card.bioExcerpt = readStr(data, 'bioExcerptText', '');
    card.location = readStr(data, 'location', '');
    card.website = readStr(data, 'websiteUrl', '');
    card.websiteName = readStr(data, 'websiteName', '');
    card.createdAtIso = readStr(data, 'createdAt', '');
    card.lastSeenAtIso = readStr(data, 'lastSeenAt', '');
    card.moderator = readBool(data, 'moderator', false);
    card.admin = readBool(data, 'admin', false);
    card.badgeCount = readNum(data, 'rawBadgeCount', readNum(data, 'badgeCount', 0));
    const featuredArr: Object[] = asArray(data['featuredBadges']);
    for (let i = 0; i < featuredArr.length && card.featuredBadges.length < 8; i++) {
      const bRec: Record<string, Object> | null = asRecord(featuredArr[i]);
      if (bRec !== null) {
        const gb: GrantedBadgeItem | null = DiscourseClient.mapDiscourseBadge(bRec);
        if (gb !== null) {
          gb.granted = true;
          card.featuredBadges.push(gb);
        }
      }
    }
    card.daysVisited = readNum(data, 'daysVisited', 0);
    card.timeReadSecs = readNum(data, 'timeReadSeconds', 0);
    card.topicsEntered = readNum(data, 'topicsEntered', 0);
    card.postsReadCount = readNum(data, 'postsReadCount', 0);
    card.likesReceived = readNum(data, 'likesReceived', 0);
    card.likesGiven = readNum(data, 'likesGiven', 0);
    card.topicCount = readNum(data, 'topicCount', 0);
    card.postCount = readNum(data, 'postCount', 0);
    card.solvedCount = readNum(data, 'solvedCount', 0);
    card.isFollowing = readBool(data, 'isFollowing', false);
    card.canFollow = readBool(data, 'canFollow', true);
    card.isSuspended = readBool(data, 'isSuspended', false);
    card.isPermanentlySuspended = readBool(data, 'isPermanentlySuspended', false);
    card.suspendedAt = readStr(data, 'suspendedAt', '').slice(0, 10);
    card.suspendedTill = readStr(data, 'suspendedTill', '').slice(0, 10);
    card.suspendReason = readStr(data, 'suspendReason', '').trim();
    card.isSilenced = readBool(data, 'isSilenced', false);
    card.isPermanentlySilenced = readBool(data, 'isPermanentlySilenced', false);
    card.silencedTill = readStr(data, 'silencedTill', '').slice(0, 10);
    card.silenceReason = readStr(data, 'silenceReason', '').trim();
    card.profileHidden = readBool(data, 'profileHidden', false);
    card.inactive = readBool(data, 'inactive', false);
    return new ApiResult<PublicUserCardModel>(true, card, res.status);
  }

  static async fetchBadgeDefinition(badgeId: number): Promise<ApiResult<GrantedBadgeItem>> {
    if (badgeId <= 0) {
      return new ApiResult<GrantedBadgeItem>(false, null, 400, '无效徽章编号');
    }
    const params: Record<string, Object> = {};
    params['badgeId'] = badgeId;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_badge_detail', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<GrantedBadgeItem>(res, '加载徽章详情失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (rec === null) {
      return new ApiResult<GrantedBadgeItem>(false, null, res.status, '徽章详情响应格式无效');
    }
    const badgeRec: Record<string, Object> = asRecord(rec['badge']) ?? rec;
    const mapped: GrantedBadgeItem | null = DiscourseClient.mapDiscourseBadge(badgeRec);
    if (mapped === null) {
      return new ApiResult<GrantedBadgeItem>(false, null, res.status, '无法解析徽章详情');
    }
    return new ApiResult<GrantedBadgeItem>(true, mapped, res.status);
  }

  static async fetchUserSummaryStats(username: string): Promise<ApiResult<UserSummaryStats>> {
    const cleanUser: string = username.trim();
    if (cleanUser.length === 0) {
      return new ApiResult<UserSummaryStats>(false, null, 400, '缺少用户名');
    }
    const params: Record<string, Object> = {};
    params['username'] = cleanUser;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_user_summary', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<UserSummaryStats>(res, '无法解析成长统计数据');
    }
    const data: Record<string, Object> | null = asRecord(res.data);
    if (data === null) {
      return new ApiResult<UserSummaryStats>(false, null, res.status, '无法解析成长统计数据');
    }
    const stats: UserSummaryStats = new UserSummaryStats();
    stats.daysVisited = readNum(data, 'daysVisited', 0);
    stats.timeReadSecs = readNum(data, 'timeReadSeconds', 0);
    stats.topicsEntered = readNum(data, 'topicsEntered', 0);
    stats.postsReadCount = readNum(data, 'postsReadCount', 0);
    stats.likesReceived = readNum(data, 'likesReceived', 0);
    stats.likesGiven = readNum(data, 'likesGiven', 0);
    stats.topicCount = readNum(data, 'topicCount', 0);
    stats.postCount = readNum(data, 'postCount', 0);
    stats.solvedCount = readNum(data, 'solvedCount', 0);
    return new ApiResult<UserSummaryStats>(true, stats, res.status);
  }

  static async toggleFollowUser(username: string, follow: boolean): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['follow'] = follow;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('toggle_follow_user', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, follow, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(
      res,
      follow ? '关注失败，请稍后重试' : '取消关注失败，请稍后重试'
    );
  }

  static async fetchUserActions(username: string, filter: string, offset: number): Promise<ApiResult<UserActivityRow[]>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    if (filter.length > 0) {
      params['filter'] = filter;
    }
    params['offset'] = Math.max(0, offset);
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_user_actions', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<UserActivityRow[]>(res, '加载用户动态失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const raw: Object[] = asArray(root !== null ? root['items'] : null);
    const items: UserActivityRow[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec === null) {
        continue;
      }
      const row: UserActivityRow = new UserActivityRow();
      row.topicId = readNum(rec, 'topicId', 0);
      row.postNumber = readNum(rec, 'postNumber', 1);
      row.title = readStr(rec, 'title', '');
      row.excerpt = readStr(rec, 'excerpt', '');
      row.categoryId = readNum(rec, 'categoryId', 0);
      row.createdAtIso = readStr(rec, 'createdAt', '');
      row.username = readNonEmptyStr(rec, 'username', username);
      row.avatarTemplate = readStr(rec, 'avatarTemplate', '');
      row.actionType = readNum(rec, 'actionType', 0);
      if (row.topicId > 0) {
        items.push(row);
      }
    }
    return new ApiResult<UserActivityRow[]>(true, items, res.status);
  }

  static async fetchUserBookmarksPage(username: string, page: number): Promise<ApiResult<BookmarkPageResult>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['page'] = Math.max(0, page);
    params['omitPageZero'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_user_bookmarks', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<BookmarkPageResult>(res, '加载书签列表失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const raw: Object[] = asArray(root !== null ? root['bookmarks'] : null);
    const items: BookmarkRowItem[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec === null) {
        continue;
      }
      const b: BookmarkRowItem = new BookmarkRowItem();
      b.id = readNum(rec, 'id', 0);
      b.bookmarkableId = readNum(rec, 'bookmarkableId', 0);
      b.bookmarkableType = readNonEmptyStr(rec, 'bookmarkableType', 'Topic');
      b.topicId = readPositiveNum(rec, 'topicId', b.bookmarkableType === 'Topic' ? b.bookmarkableId : 0);
      b.postNumber = readPositiveNum(rec, 'postNumber', 1);
      b.title = readStr(rec, 'title', '');
      b.fancyTitle = readStr(rec, 'fancyTitle', '');
      b.excerpt = readStr(rec, 'excerpt', '');
      b.name = readStr(rec, 'name', '');
      b.reminderAtIso = readStr(rec, 'reminderAt', '');
      b.createdAtIso = readStr(rec, 'createdAt', '');
      b.username = readStr(rec, 'username', '');
      b.avatarTemplate = readStr(rec, 'avatarTemplate', '');
      items.push(b);
    }
    const out: BookmarkPageResult = new BookmarkPageResult();
    out.items = items;
    out.hasMore = readBool(root, 'hasMore', items.length >= 20);
    return new ApiResult<BookmarkPageResult>(true, out, res.status);
  }

  static async fetchUserBookmarks(username: string, page: number): Promise<ApiResult<BookmarkRowItem[]>> {
    const res: ApiResult<BookmarkPageResult> = await DiscourseClient.fetchUserBookmarksPage(username, page);
    if (!res.ok || res.data === null) {
      return new ApiResult<BookmarkRowItem[]>(
        false,
        null,
        res.status,
        res.errorMessage,
        res.challengeRequired,
        res.authRequired
      );
    }
    return new ApiResult<BookmarkRowItem[]>(true, res.data.items, res.status);
  }

  static async fetchUserBadges(username: string, isBackground: boolean = false): Promise<ApiResult<GrantedBadgeItem[]>> {
    const cleanUser: string = username.trim();
    const isUserQuery: boolean = cleanUser.length > 0;
    const requestGeneration: number = ArkWebApiBridge.shared().getSessionGen();
    let res: DiscourseCallResult;
    if (isUserQuery) {
      const p1: Record<string, Object> = {};
      p1['username'] = cleanUser;
      p1['background'] = isBackground;
      p1['allowUnderscoreFallback'] = isBackground;
      res = await DiscourseClient.callDiscourse('fetch_user_badges', p1);
      if (!res.ok && !isBackground && requestGeneration === ArkWebApiBridge.shared().getSessionGen() &&
        res.status === 404 && !res.isChallenge) {
        const healedMissingT: boolean = await ArkWebApiBridge.shared().tryHealMissingSessionCookie();
        if (healedMissingT && requestGeneration === ArkWebApiBridge.shared().getSessionGen()) {
          const pHeal: Record<string, Object> = {};
          pHeal['username'] = cleanUser;
          pHeal['background'] = false;
          pHeal['allowUnderscoreFallback'] = true;
          res = await DiscourseClient.callDiscourse('fetch_user_badges', pHeal);
        } else if (requestGeneration === ArkWebApiBridge.shared().getSessionGen()) {
          const pFallback: Record<string, Object> = {};
          pFallback['username'] = cleanUser;
          pFallback['background'] = false;
          pFallback['allowUnderscoreFallback'] = true;
          res = await DiscourseClient.callDiscourse('fetch_user_badges', pFallback);
        }
      } else if (!res.ok && !isBackground && requestGeneration === ArkWebApiBridge.shared().getSessionGen() &&
        res.status === 400 && !res.isChallenge) {
        const pFallback: Record<string, Object> = {};
        pFallback['username'] = cleanUser;
        pFallback['background'] = false;
        pFallback['allowUnderscoreFallback'] = true;
        res = await DiscourseClient.callDiscourse('fetch_user_badges', pFallback);
      }
    } else {
      const pAll: Record<string, Object> = {};
      pAll['background'] = isBackground;
      pAll['filterListableEnabled'] = true;
      res = await DiscourseClient.callDiscourse('fetch_all_site_badges', pAll);
    }
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<GrantedBadgeItem[]>(res, '加载徽章列表失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const raw: Object[] = asArray(root !== null ? root['badges'] : null);
    const out: GrantedBadgeItem[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec !== null) {
        const gb: GrantedBadgeItem | null = DiscourseClient.mapDiscourseBadge(rec);
        if (gb !== null) {
          if (isUserQuery) {
            gb.granted = true;
          }
          out.push(gb);
        }
      }
    }
    return new ApiResult<GrantedBadgeItem[]>(true, out, res.status);
  }

  static async setUserBadgeTitle(username: string, userBadgeId: number): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['userBadgeId'] = userBadgeId;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('set_user_badge_title', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '设置徽章头衔失败');
  }

  static async fetchReadTopics(page: number = 0, forceRefresh: boolean = false): Promise<ApiResult<FeedPageResult>> {
    const bridge = ArkWebApiBridge.shared();
    const generation: number = bridge.getSessionGen();
    const owner: string = generation.toString();
    const currentPage: number = Math.max(0, page);
    if (currentPage === 0 && !forceRefresh) {
      const cached = DiscourseClient.readHistoryPageZero.get(owner);
      if (cached !== undefined) {
        return new ApiResult<FeedPageResult>(true, cached, 200);
      }
    }
    const key: string = owner + ':' + currentPage.toString();
    const pending = DiscourseClient.pendingReadHistory.get(key);
    if (pending !== undefined) {
      return pending;
    }
    const request: Promise<ApiResult<FeedPageResult>> = DiscourseClient.fetchReadTopicsPage(currentPage, generation, owner);
    DiscourseClient.pendingReadHistory.set(key, request);
    try {
      return await request;
    } finally {
      if (DiscourseClient.pendingReadHistory.get(key) === request) {
        DiscourseClient.pendingReadHistory.delete(key);
      }
    }
  }

  private static mapDiscourseTopicUser(rec: Record<string, Object> | null): TopicUser {
    return DiscourseMappers.mapDiscourseTopicUser(rec);
  }

  private static mapDiscourseTopicSummary(
    rec: Record<string, Object>,
    privateMessages: boolean = false,
    viewerLower: string = ''
  ): TopicSummary {
    return DiscourseMappers.mapDiscourseTopicSummary(rec, DiscourseClient.categoryCache, privateMessages, viewerLower);
  }

  private static async fetchReadTopicsPage(page: number, generation: number,
    owner: string): Promise<ApiResult<FeedPageResult>> {
    const params: Record<string, Object> = {};
    params['page'] = page;
    params['background'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_read_history_topics', params);
    if (ArkWebApiBridge.shared().getSessionGen() !== generation) {
      return new ApiResult<FeedPageResult>(false, null, 0, '登录状态已变化');
    }
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<FeedPageResult>(res, '加载阅读历史失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
    const pageResult: FeedPageResult = new FeedPageResult();
    pageResult.nextPage = page + 1;
    pageResult.hasMore = readBool(root, 'hasMore', false);
    for (let i = 0; i < rawTopics.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (rec !== null) {
        pageResult.topics.push(DiscourseClient.mapDiscourseTopicSummary(rec));
      }
    }
    if (page === 0) {
      DiscourseClient.readHistoryPageZero.put(owner, pageResult, 60000);
    }
    return new ApiResult<FeedPageResult>(true, pageResult, res.status);
  }

  static async fetchUserPendingPosts(username: string): Promise<ApiResult<UserActivityRow[]>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_pending_posts', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<UserActivityRow[]>(res, '加载待审核内容失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const raw: Object[] = asArray(rec !== null ? rec['items'] : null);
    const items: UserActivityRow[] = [];
    for (let i = 0; i < raw.length; i++) {
      const item: Record<string, Object> | null = asRecord(raw[i]);
      if (item === null) {
        continue;
      }
      const row: UserActivityRow = new UserActivityRow();
      row.topicId = readNum(item, 'topicId', 0);
      row.title = readNonEmptyStr(item, 'title', '待审核内容');
      row.excerpt = readStr(item, 'rawText', '');
      row.categoryId = readNum(item, 'categoryId', 0);
      row.createdAtIso = readStr(item, 'createdAt', '');
      row.username = readNonEmptyStr(item, 'username', username);
      items.push(row);
    }
    return new ApiResult<UserActivityRow[]>(true, items, res.status);
  }

  static async fetchUserFollowFeed(username: string, page: number = 0): Promise<ApiResult<FollowFeedRow[]>> {
    const cleanPage: number = Math.max(0, Math.floor(page));
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const cursorPrefix: string = gen.toString() + ':' + username.trim().toLowerCase() + ':';
    let cursor: string = '';
    if (cleanPage === 0) {
      const staleKeys: string[] = [];
      DiscourseClient.userFollowFeedActivityCursors.forEach((_v: string, k: string) => {
        if (k.startsWith(cursorPrefix)) {
          staleKeys.push(k);
        }
      });
      for (let i = 0; i < staleKeys.length; i++) {
        DiscourseClient.userFollowFeedActivityCursors.delete(staleKeys[i]);
      }
    } else {
      const saved: string | undefined = DiscourseClient.userFollowFeedActivityCursors.get(cursorPrefix + cleanPage.toString());
      if (saved === '__EXHAUSTED__') {
        return new ApiResult<FollowFeedRow[]>(true, [], 200);
      }
      if (saved !== undefined && saved.trim().length > 0) {
        cursor = saved.trim();
      }
    }
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['page'] = cleanPage;
    params['limit'] = 30;
    if (cursor.length > 0) {
      params['createdBefore'] = cursor;
    } else if (cleanPage > 0) {
      params['skipPrimaryPostsEndpoint'] = true;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_user_follow_feed', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<FollowFeedRow[]>(res, '加载关注动态失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const hasMore: boolean = readBool(root, 'hasMore', false);
    const nextCursor: string = readStr(root, 'nextCursor', '').trim();
    if (gen === ArkWebApiBridge.shared().getSessionGen()) {
      const nextKey: string = cursorPrefix + (cleanPage + 1).toString();
      if (hasMore && nextCursor.length > 0) {
        DiscourseClient.userFollowFeedActivityCursors.set(nextKey, nextCursor);
      } else if (cleanPage === 0 || cursor.length > 0) {
        DiscourseClient.userFollowFeedActivityCursors.set(nextKey, '__EXHAUSTED__');
      }
    }
    const rawPosts: Object[] = asArray(root !== null ? root['items'] : null);
    const out: FollowFeedRow[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec === null) {
        continue;
      }
      const row: FollowFeedRow = new FollowFeedRow();
      row.topicId = readPositiveNum(rec, 'topicId', 0);
      row.postNumber = readNum(rec, 'postNumber', 1);
      row.title = readStr(rec, 'title', '');
      row.excerpt = readStr(rec, 'excerpt', '');
      row.categoryId = readNum(rec, 'categoryId', 0);
      row.createdAtIso = readStr(rec, 'createdAt', '');
      row.username = readStr(rec, 'username', '');
      row.displayName = readNonEmptyStr(rec, 'displayName', row.username);
      row.avatarTemplate = readStr(rec, 'avatarTemplate', '');
      if (row.topicId > 0) {
        out.push(row);
      }
    }
    return new ApiResult<FollowFeedRow[]>(true, out, res.status);
  }

  static async fetchUserFollowUsers(username: string, kind: 'following' | 'followers'): Promise<ApiResult<TopicUser[]>> {
    const params: Record<string, Object> = {};
    params['username'] = username;
    params['followers'] = kind === 'followers';
    params['includeMutual'] = false;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_user_follow_list', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<TopicUser[]>(res, '关注列表解析失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['users'] : null);
    const users: TopicUser[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec !== null) {
        users.push(DiscourseClient.mapDiscourseTopicUser(rec));
      }
    }
    return new ApiResult<TopicUser[]>(true, users, res.status);
  }

  static async createPostBoost(postId: number, raw: string): Promise<ApiResult<boolean>> {
    const trimmed: string = raw.trim();
    const stats: BoostInputStats = BoostInputStats.compute(trimmed);
    if (stats.isEmpty) {
      return new ApiResult<boolean>(false, null, 0, '请输入助力内容');
    }
    if (stats.exceedsLength) {
      return new ApiResult<boolean>(
        false,
        null,
        0,
        '助力内容不能超过 ' + BoostInputStats.MAX_BOOST_VISIBLE_LENGTH.toString() + ' 字（当前 ' + stats.visibleLength.toString() + ' 字）'
      );
    }
    if (stats.exceedsEmojiLimit) {
      return new ApiResult<boolean>(
        false,
        null,
        0,
        '助力最多包含 ' + BoostInputStats.MAX_BOOST_EMOJI_COUNT.toString() + ' 个表情（当前 ' + stats.emojiCount.toString() + ' 个）'
      );
    }
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['raw'] = trimmed;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('create_post_boost', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '发送短评失败');
  }

  static async deletePostBoost(boostId: number): Promise<ApiResult<boolean>> {
    if (boostId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效的助力记录');
    }
    const params: Record<string, Object> = {};
    params['boostId'] = boostId;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('delete_post_boost', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '删除助力失败');
  }

  static async toggleAcceptAnswer(postId: number, accept: boolean): Promise<ApiResult<boolean>> {
    if (postId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效楼层');
    }
    const op: string = accept ? 'accept_solution' : 'unaccept_solution';
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse(op, params);
    if (res.ok) {
      return new ApiResult<boolean>(true, accept, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, accept ? '采纳解答失败' : '取消采纳失败');
  }

  static async openOrCreateDirectChatChannel(
    targetUsername: string,
    selfUsername: string = ''
  ): Promise<ApiResult<number>> {
    const clean: string = targetUsername.trim().replace(/^[@＠]+/, '').trim();
    if (clean.length === 0) {
      return new ApiResult<number>(false, null, 0, '目标用户名无效');
    }
    if (selfUsername.trim().length > 0 && selfUsername.trim().toLowerCase() === clean.toLowerCase()) {
      return new ApiResult<number>(false, null, 0, '不能向自己发起一对一聊天');
    }
    const params: Record<string, Object> = {};
    params['targetUsername'] = clean;
    if (selfUsername.trim().length > 0) {
      params['selfUsername'] = selfUsername.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('open_direct_chat_channel', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<number>(res, '无法向该用户发起聊天');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const id: number = readPositiveNum(root, 'id', 0);
    if (id > 0) {
      return new ApiResult<number>(true, id, res.status);
    }
    return new ApiResult<number>(false, null, res.status, '无法获取聊天频道编号');
  }

  static async saveBookmarkWithReminder(
    bookmarkableId: number,
    name: string = '',
    reminderAtIso: string = '',
    existingBookmarkId: number = 0,
    bookmarkableType: string = 'Post',
    topicIdForCache: number = 0
  ): Promise<ApiResult<number>> {
    if (bookmarkableId <= 0) {
      return new ApiResult<number>(false, null, 0, '无效书签目标');
    }
    const params: Record<string, Object> = {};
    params['bookmarkableId'] = bookmarkableId;
    params['bookmarkableType'] = bookmarkableType.trim().toLowerCase() === 'topic' ? 'Topic' : 'Post';
    params['autoDeletePreference'] = 0;
    if (existingBookmarkId > 0) {
      params['existingBookmarkId'] = existingBookmarkId;
    }
    if (name.trim().length > 0) {
      params['name'] = name.trim();
    }
    if (reminderAtIso.trim().length > 0) {
      params['reminderAt'] = reminderAtIso.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('save_bookmark', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<number>(res, '保存书签失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const id: number = readPositiveNum(rec, 'id', existingBookmarkId > 0 ? existingBookmarkId : 0);
    if (id > 0 && topicIdForCache > 0) {
      DiscourseClient.putTopicBookmarkId(topicIdForCache, id);
    }
    return new ApiResult<number>(true, id, res.status);
  }

  static async flagPost(postId: number, flagTypeId: number = 4, message: string = ''): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    params['flagTypeId'] = flagTypeId;
    if (message.trim().length > 0) {
      params['message'] = message.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('flag_post', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '举报提交失败');
  }

  static async requestUserDataExport(): Promise<ApiResult<boolean>> {
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('request_user_archive', {});
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '申请导出账号归档失败');
  }

  private static mapDiscourseCloudDraft(rec: Record<string, Object>): CloudDraftItem | null {
    return DiscourseMappers.mapDiscourseCloudDraft(rec);
  }

  static async fetchCloudDrafts(): Promise<ApiResult<CloudDraftItem[]>> {
    const params: Record<string, Object> = {};
    if (ArkWebApiBridge.shared().consumeForceRetryFlag(false)) {
      params['forceRetry'] = true;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_cloud_drafts', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<CloudDraftItem[]>(res, '草稿加载失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['drafts'] : null);
    const out: CloudDraftItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec === null) {
        continue;
      }
      const item: CloudDraftItem | null = DiscourseClient.mapDiscourseCloudDraft(rec);
      if (item !== null && (item.raw.trim().length > 0 || item.title.trim().length > 0 || item.recipients.trim().length > 0)) {
        out.push(item);
      }
    }
    return new ApiResult<CloudDraftItem[]>(true, out, res.status);
  }

  static async fetchCloudDraft(key: string): Promise<ApiResult<DraftLookup>> {
    const params: Record<string, Object> = {};
    params['draftKey'] = key;
    params['background'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_cloud_draft_by_key', params);
    if (!res.ok) {
      return new ApiResult<DraftLookup>(false, null, res.status, '云端草稿暂不可用', res.isChallenge, res.isUnauthenticated);
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const sequence: number = readNum(root, 'sequence', -1);
    if (root === null || !Number.isInteger(sequence) || sequence < 0) {
      return new ApiResult<DraftLookup>(false, null, res.status, '云端草稿暂不可用');
    }
    const lookup: DraftLookup = new DraftLookup();
    lookup.sequence = sequence;
    const draftRec: Record<string, Object> | null = asRecord(root['draft']);
    if (draftRec !== null) {
      lookup.item = DiscourseClient.mapDiscourseCloudDraft(draftRec);
    }
    return new ApiResult<DraftLookup>(true, lookup, res.status);
  }

  static async saveCloudDraft(
    draftKey: string,
    sequence: number,
    raw: string,
    action: string = 'reply',
    title: string = '',
    categoryId: number = 0,
    tags: string[] = [],
    topicId: number = 0,
    replyToPostNumber: number = 0,
    recipients: string = ''
  ): Promise<ApiResult<number>> {
    const params: Record<string, Object> = {};
    params['draftKey'] = draftKey;
    params['sequence'] = sequence;
    params['replyRaw'] = raw;
    params['action'] = action;
    params['tags'] = tags;
    params['background'] = true;
    if (title.trim().length > 0) {
      params['title'] = title.trim();
    }
    if (categoryId > 0) {
      params['categoryId'] = categoryId;
    }
    if (topicId > 0) {
      params['topicId'] = topicId;
    }
    if (replyToPostNumber > 0) {
      params['replyToPostNumber'] = replyToPostNumber;
    }
    if (recipients.trim().length > 0) {
      params['recipients'] = recipients.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('save_cloud_draft', params);
    if (!res.ok) {
      if (res.status === 409) {
        return new ApiResult<number>(false, null, 409, '云端版本已变化，请核对草稿');
      }
      return DiscourseClient.discourseFailureToApiResult<number>(res, '保存云端草稿失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const next: number = readNum(root, 'draftSequence', -1);
    if (Number.isInteger(next) && next > sequence) {
      return new ApiResult<number>(true, next, res.status);
    }
    return new ApiResult<number>(false, null, 409, '云端版本已变化，请核对草稿');
  }

  static async deleteCloudDraft(draftKey: string, sequence: number, background: boolean = false): Promise<ApiResult<boolean>> {
    const generation: number = ArkWebApiBridge.shared().getSessionGen();
    const params: Record<string, Object> = {};
    params['draftKey'] = draftKey;
    params['sequence'] = sequence;
    params['background'] = background;
    params['preserveNewerVersion'] = false;
    params['verify'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('delete_cloud_draft', params);
    if (generation !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<boolean>(false, null, 0, '账号已切换，删除未确认');
    }
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<boolean>(res, '删除草稿失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (!readBool(rec, 'deleted', false)) {
      return new ApiResult<boolean>(false, null, 409, '云端草稿仍存在，已保留最新版本，请重新确认');
    }
    return new ApiResult<boolean>(true, true, res.status);
  }

  private static chatDirectoryInFlight: Map<string, Promise<ApiResult<DirectChatSnapshot>>> =
    new Map<string, Promise<ApiResult<DirectChatSnapshot>>>();

  static async fetchDirectChatUnread(userId: number, username: string = ''): Promise<boolean | null> {
    if (userId <= 0 || DiscourseClient.isDirectChatSnapshotLocallyDeferred()) {
      return null;
    }
    const result: ApiResult<DirectChatSnapshot> = await DiscourseClient.fetchDirectChatSnapshot(userId, username, false);
    if (!result.ok || result.data === null) {
      return null;
    }
    if (username.trim().length === 0) {
      return result.data.unread;
    }
    return ChatRuntimeStore.getOwner() === username.trim().toLowerCase() ? ChatRuntimeStore.hasUnreadDirect() : null;
  }

  static async pollDirectChatUnreadBackground(
    userId: number,
    username: string = ''
  ): Promise<'ok' | 'deferred' | 'failed'> {
    if (userId <= 0 || DiscourseClient.isDirectChatSnapshotLocallyDeferred()) {
      return 'deferred';
    }
    const result: ApiResult<DirectChatSnapshot> = await DiscourseClient.fetchDirectChatSnapshot(userId, username, false);
    if (result.ok && result.data !== null) {
      return 'ok';
    }
    if (result.localCooldown) {
      return 'deferred';
    }
    return 'failed';
  }

  static isDirectChatSnapshotLocallyDeferred(nowMs: number = Date.now()): boolean {
    return DiscourseClient.getServerRateLimitUntilMs() > nowMs ||
      NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(nowMs) ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      ArkWebApiBridge.shared().isPostVerifyBackgroundQuietActive(nowMs);
  }

  /**
   * 拉取完整原生聊天频道快照（私聊 + 公开频道 + 未读跟踪 + 游标，1:1 对齐 Android `fetchDirectChatSnapshot` v1.1.64）：
   * `interactive = true` 时不携带 `Discourse-Background: true`，避免过盾后 20s 后台静默期锁死用户主动打开的聊天目录。
   */
  static async fetchDirectChatSnapshot(
    userId: number,
    username: string = '',
    interactive: boolean = false
  ): Promise<ApiResult<DirectChatSnapshot>> {
    const key: string = ArkWebApiBridge.shared().getSessionGen().toString() + ':' +
      userId.toString() + ':' + username.trim().toLowerCase();
    const pending: Promise<ApiResult<DirectChatSnapshot>> | undefined = DiscourseClient.chatDirectoryInFlight.get(key);
    if (pending !== undefined) {
      return pending;
    }
    const request: Promise<ApiResult<DirectChatSnapshot>> =
      DiscourseClient.readDirectChatDirectory(userId, username, interactive);
    DiscourseClient.chatDirectoryInFlight.set(key, request);
    try {
      return await request;
    } finally {
      DiscourseClient.chatDirectoryInFlight.delete(key);
    }
  }

  private static async readDirectChatDirectory(
    userId: number, username: string, interactive: boolean
  ): Promise<ApiResult<DirectChatSnapshot>> {
    if (userId <= 0) {
      return new ApiResult<DirectChatSnapshot>(false, null, 401, '请先登录后使用聊天', false, true);
    }
    if (!interactive && DiscourseClient.isDirectChatSnapshotLocallyDeferred()) {
      return new ApiResult<DirectChatSnapshot>(false, null, 503, '后台连接暂缓，稍后自动恢复', false, false, true);
    }
    const startGen: number = ArkWebApiBridge.shared().getSessionGen();
    const params: Record<string, Object> = {};
    params['background'] = !interactive;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_chat_channels', params);
    if (startGen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<DirectChatSnapshot>(false, null, 401, '账号已切换', false, true);
    }
    if (!res.ok) {
      if (res.localCooldown === true) {
        return new ApiResult<DirectChatSnapshot>(false, null, res.status, res.errorMessageZh, false, false, true);
      }
      if (res.isChallenge) {
        return new ApiResult<DirectChatSnapshot>(false, null, res.status, '需要完成站点验证后重新加载', true, false);
      }
      if (res.status === 401 || (res.status === 403 && res.isUnauthenticated)) {
        return new ApiResult<DirectChatSnapshot>(false, null, res.status, '登录状态已失效，请重新登录', false, true);
      }
      return DiscourseClient.discourseFailureToApiResult<DirectChatSnapshot>(res, '加载聊天频道列表失败');
    }
    const dataRec: Record<string, Object> | null = asRecord(res.data);
    let snapshot: DirectChatSnapshot | null = null;
    if (
      dataRec !== null &&
      (
        dataRec['directMessageChannels'] !== undefined ||
        dataRec['channelTracking'] !== undefined ||
        dataRec['hasDirectMessageChannels'] !== undefined ||
        dataRec['hasChannelTracking'] !== undefined
      )
    ) {
      snapshot = DirectChatUnread.parseDirectChatSnapshotFromCoreDto(dataRec, userId);
    } else {
      const root: Record<string, Object> | null = asRecord(dataRec !== null ? dataRec['rawRoot'] : null);
      snapshot = DirectChatUnread.parseDirectChatSnapshot(root, userId);
    }
    if (snapshot === null) {
      return new ApiResult<DirectChatSnapshot>(false, null, res.status, '聊天会话数据格式异常');
    }
    for (let i = 0; i < snapshot.channels.length; i++) {
      if (snapshot.channels[i].peer.length > 0 && snapshot.channels[i].avatar.length > 0) {
        DiscourseClient.cacheUserAvatar(snapshot.channels[i].peer, snapshot.channels[i].avatar);
      }
    }
    if (username.trim().length > 0) {
      ChatRuntimeStore.applySnapshot(username, snapshot);
    }
    HarmonyMessageBusClient.shared().syncChatChannelCursors(snapshot.cursors);
    return new ApiResult<DirectChatSnapshot>(true, snapshot, res.status);
  }

  /**
   * 拉取指定聊天频道历史消息（经统一 Rust `fetch_chat_history`）。
   */
  static async fetchChatHistory(
    channelId: number,
    beforeMessageId: number = 0,
    background: boolean = false
  ): Promise<ApiResult<ChatMessage[]>> {
    if (channelId <= 0) {
      return new ApiResult<ChatMessage[]>(false, null, 400, '无效聊天频道');
    }
    const startGen: number = ArkWebApiBridge.shared().getSessionGen();
    const params: Record<string, Object> = {};
    params['channelId'] = channelId;
    if (beforeMessageId > 0) {
      params['beforeMessageId'] = beforeMessageId;
    }
    params['pageSize'] = 30;
    params['background'] = background;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_chat_history', params);
    if (startGen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<ChatMessage[]>(false, null, 401, '账号已切换', false, true);
    }
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<ChatMessage[]>(false, null, res.status, '需要完成站点安全验证', true, false);
      }
      if (res.status === 401 || res.status === 403) {
        return new ApiResult<ChatMessage[]>(false, null, res.status, '无权访问该聊天会话或登录已失效', false, res.status === 401);
      }
      return DiscourseClient.discourseFailureToApiResult<ChatMessage[]>(res, '加载聊天记录失败');
    }
    const dataRec: Record<string, Object> | null = asRecord(res.data);
    let messages: ChatMessage[] | null = null;
    if (dataRec !== null && Array.isArray(dataRec['messages'])) {
      messages = parseChatMessagesFromCoreDto(dataRec);
    } else {
      const root: Record<string, Object> | null = asRecord(dataRec !== null ? dataRec['rawRoot'] : null);
      messages = parseChatMessages(root, channelId);
    }
    if (messages === null) {
      return new ApiResult<ChatMessage[]>(false, null, res.status, '无法解析聊天记录');
    }
    for (let i = 0; i < messages.length; i++) {
      if (messages[i].author.length > 0 && messages[i].avatar.length > 0) {
        DiscourseClient.cacheUserAvatar(messages[i].author, messages[i].avatar);
      }
    }
    return new ApiResult<ChatMessage[]>(true, messages, res.status);
  }

  /**
   * 发送聊天消息（经统一 Rust `send_chat_message`）。
   */
  static async sendChatMessage(
    channelId: number,
    message: string,
    inReplyToId: number = 0,
    uploadId: number = 0
  ): Promise<ApiResult<number>> {
    if (channelId <= 0) {
      return new ApiResult<number>(false, null, 400, '无效聊天频道');
    }
    if (message.trim().length === 0 && uploadId <= 0) {
      return new ApiResult<number>(false, null, 400, '消息内容不能为空');
    }
    const params: Record<string, Object> = {};
    params['channelId'] = channelId;
    params['message'] = message;
    if (inReplyToId > 0) {
      params['replyToId'] = inReplyToId;
    }
    if (uploadId > 0) {
      params['uploadId'] = uploadId;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('send_chat_message', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<number>(res, '发送聊天消息失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const messageId: number = readPositiveNum(root, 'messageId', 0);
    if (messageId > 0) {
      return new ApiResult<number>(true, messageId, res.status);
    }
    return new ApiResult<number>(false, null, res.status, '未确认发送结果，请先刷新核对');
  }

  /**
   * 标记聊天频道已读至指定消息 ID（经统一 Rust `mark_chat_read`）。
   */
  static async markChatChannelRead(channelId: number, messageId: number): Promise<ApiResult<boolean>> {
    if (channelId <= 0 || messageId <= 0) {
      return new ApiResult<boolean>(false, null, 400, '无效已读游标');
    }
    if (
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > Date.now()
    ) {
      return new ApiResult<boolean>(false, null, 429, '请求较频繁，稍后再试');
    }
    const params: Record<string, Object> = {};
    params['channelId'] = channelId;
    params['messageId'] = messageId;
    params['background'] = true;
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('mark_chat_read', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '未能标为已读');
  }

  /**
   * 上传聊天附件（`upload_type = "chat-composer"`，1:1 对齐 Android `uploadChatFile`）。
   */
  static async uploadChatFile(
    channelId: number,
    fileName: string,
    mimeType: string,
    bytes: Uint8Array
  ): Promise<ApiResult<ChatAttachment>> {
    if (channelId <= 0) {
      return new ApiResult<ChatAttachment>(false, null, 400, '无效聊天频道');
    }
    const upRes: ApiResult<UploadMediaResult> = await DiscourseClient.uploadMediaBytes(
      fileName,
      mimeType,
      bytes,
      'chat-composer'
    );
    if (!upRes.ok || upRes.data === null) {
      return new ApiResult<ChatAttachment>(
        false,
        null,
        upRes.status,
        upRes.errorMessage.length > 0 ? upRes.errorMessage : '附件上传失败',
        upRes.challengeRequired,
        upRes.authRequired
      );
    }
    const data: UploadMediaResult = upRes.data;
    const rawUrl: string = data.url.trim().length > 0 ? data.url : data.shortUrl;
    const isImageMime: boolean = mimeType.trim().toLowerCase().startsWith('image/');
    const built: ChatAttachment | null = buildChatAttachment(
      data.uploadId,
      data.originalFilename.length > 0 ? data.originalFilename : fileName,
      rawUrl,
      '',
      '',
      data.width,
      data.height,
      isImageMime || (data.width > 0 && data.height > 0)
    );
    if (built === null) {
      return new ApiResult<ChatAttachment>(false, null, upRes.status, '未取得有效的附件信息，请检查后重新选择');
    }
    return new ApiResult<ChatAttachment>(true, built, upRes.status);
  }

  /**
   * 拉取社区模板列表（`GET /discourse_templates`，1:1 对齐 Android `fetchForumTemplates`）。
   */
  static async fetchForumTemplates(): Promise<ApiResult<ForumChatTemplate[]>> {
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_forum_templates');
    if (!res.ok) {
      if (res.status === 401 || res.status === 403) {
        return new ApiResult<ForumChatTemplate[]>(false, null, res.status, '请先登录后使用模板', false, true);
      }
      return DiscourseClient.discourseFailureToApiResult<ForumChatTemplate[]>(res, '模板数据格式异常');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['templates'] : null);
    const out: ForumChatTemplate[] = [];
    for (let i = 0; i < arr.length; i++) {
      const row: Record<string, Object> | null = asRecord(arr[i]);
      if (row === null) {
        continue;
      }
      const id: number = readPositiveNum(row, 'id', 0);
      const title: string = readStr(row, 'title', '').trim();
      const content: string = readStr(row, 'content', '');
      if (id <= 0 || title.length === 0 || content.length === 0) {
        continue;
      }
      const tags: string[] = DiscourseClient.parseTagNames(row['tags']);
      const usages: number = readNum(row, 'usages', 0);
      out.push(new ForumChatTemplate(id, title, content, tags, usages));
    }
    return new ApiResult<ForumChatTemplate[]>(true, out, res.status);
  }

  static async recordForumTemplateUse(templateId: number): Promise<void> {
    if (templateId <= 0) {
      return;
    }
    try {
      const params: Record<string, Object> = {};
      params['id'] = templateId;
      await DiscourseClient.callDiscourse('record_template_use', params);
    } catch (_err) {
      // Best-effort usage counter
    }
  }

  static syncEnabledReactionsFromPreloadedJson(preloadedJson: string): void {
    const trimmed: string = preloadedJson.trim();
    if (trimmed.length === 0) {
      return;
    }
    try {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(trimmed);
      if (root === null) {
        return;
      }
      const rawSettings: Object | undefined = root['siteSettings'];
      let settingsObj: Record<string, Object> | null = null;
      if (typeof rawSettings === 'string') {
        settingsObj = DiscourseClient.parseJsonObject(rawSettings as string);
      } else {
        settingsObj = asRecord(rawSettings);
      }
      if (settingsObj === null) {
        return;
      }
      const enabled: string = readStr(settingsObj, 'discourse_reactions_enabled_reactions', '').trim();
      const likeReaction: string = readStr(settingsObj, 'discourse_reactions_reaction_for_like', 'heart').trim();
      if (enabled.length > 0) {
        const effectiveLike: string = likeReaction.length > 0 ? likeReaction : 'heart';
        LinuxDoEmojiCatalog.updateEnabledReactions(enabled, effectiveLike);
        SessionStore.saveEnabledReactions(effectiveLike + '|' + enabled);
      }
    } catch (_err) {
      // ignore malformed preload payload
    }
  }

  private static inFlightSiteEmojisPromise: Promise<boolean> | null = null;
  private static siteEmojisRetryAfterMs: number = 0;

  static async fetchSiteEmojis(): Promise<boolean> {
    if (LinuxDoEmojiCatalog.hasSyncedServerEmojis()) {
      return true;
    }
    const nowMs: number = Date.now();
    if (nowMs < DiscourseClient.siteEmojisRetryAfterMs) {
      return false;
    }
    if (
      NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(nowMs) ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      ArkWebApiBridge.shared().isVerifyingOrHasInFlightForeground()
    ) {
      return false;
    }
    if (DiscourseClient.inFlightSiteEmojisPromise !== null) {
      return DiscourseClient.inFlightSiteEmojisPromise;
    }
    const job: Promise<boolean> = (async (): Promise<boolean> => {
      const params: Record<string, Object> = {};
      params['background'] = true;
      params['singleAttempt'] = true;
      const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_site_emojis', params);
      if (!res.ok) {
        DiscourseClient.siteEmojisRetryAfterMs = Date.now() + 60_000;
        return false;
      }
      const root: Record<string, Object> | null = asRecord(res.data);
      const rawEntries: Object[] = asArray(root !== null ? root['entries'] : null);
      const entries: ServerEmojiEntry[] = [];
      for (let i = 0; i < rawEntries.length; i++) {
        const obj: Record<string, Object> | null = asRecord(rawEntries[i]);
        const name: string = readStr(obj, 'name', '').trim();
        const url: string = readStr(obj, 'url', '').trim();
        const group: string = readStr(obj, 'group', 'default').trim() || 'default';
        if (name.length > 0 && url.length > 0) {
          entries.push(new ServerEmojiEntry(group, name, url));
        }
      }
      if (entries.length > 0) {
        LinuxDoEmojiCatalog.registerDynamicServerEmojis(entries);
        DiscourseClient.siteEmojisRetryAfterMs = 0;
        return true;
      }
      DiscourseClient.siteEmojisRetryAfterMs = Date.now() + 60_000;
      return false;
    })().finally(() => {
      if (DiscourseClient.inFlightSiteEmojisPromise === job) {
        DiscourseClient.inFlightSiteEmojisPromise = null;
      }
    });
    DiscourseClient.inFlightSiteEmojisPromise = job;
    return job;
  }

  static async fetchPostRevisions(postId: number, revision: number = 0): Promise<ApiResult<PostRevisionModel>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    if (revision > 0) {
      params['revision'] = revision;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_post_revisions', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<PostRevisionModel>(res, '加载编辑历史失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    if (root === null) {
      return new ApiResult<PostRevisionModel>(false, null, res.status, '编辑记录解析失败');
    }
    const rev: PostRevisionModel = new PostRevisionModel();
    rev.postId = postId;
    rev.currentRevision = readNum(root, 'currentRevision', revision > 0 ? revision : 2);
    rev.previousRevision = readNum(root, 'previousRevision', 0);
    rev.nextRevision = readNum(root, 'nextRevision', 0);
    rev.versionCount = readNum(root, 'versionCount', rev.currentRevision);
    rev.username = readStr(root, 'username', '');
    rev.displayName = readStr(root, 'displayName', '');
    rev.avatarTemplate = readStr(root, 'avatarTemplate', '');
    rev.createdAtIso = readStr(root, 'createdAt', '');
    rev.editReason = readStr(root, 'editReason', '');
    rev.bodyChangesHtml = readStr(root, 'bodyChangesHtml', '');
    rev.titleChangesHtml = readStr(root, 'titleChangesHtml', '');
    return new ApiResult<PostRevisionModel>(true, rev, res.status);
  }

  static async fetchReactionUsers(postId: number, reactionId: string = ''): Promise<ApiResult<ReactionUserGroup[]>> {
    const params: Record<string, Object> = {};
    params['postId'] = postId;
    if (reactionId.trim().length > 0) {
      params['reactionId'] = reactionId.trim();
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_reaction_users', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<ReactionUserGroup[]>(res, '加载表态用户失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['groups'] : null);
    const groups: ReactionUserGroup[] = [];
    for (let i = 0; i < arr.length; i++) {
      const gRec: Record<string, Object> | null = asRecord(arr[i]);
      const gid: string = readStr(gRec, 'id', '').trim();
      if (gRec === null || gid.length === 0) {
        continue;
      }
      const grp: ReactionUserGroup = new ReactionUserGroup();
      grp.id = gid;
      const rawUsers: Object[] = asArray(gRec['users']);
      for (let j = 0; j < rawUsers.length; j++) {
        const uRec: Record<string, Object> | null = asRecord(rawUsers[j]);
        const uname: string = readStr(uRec, 'username', '').trim();
        if (uname.length > 0) {
          const entry: ReactionUserEntry = new ReactionUserEntry();
          entry.username = uname;
          entry.name = readStr(uRec, 'name', '');
          entry.avatarTemplate = readStr(uRec, 'avatarTemplate', '');
          grp.users.push(entry);
        }
      }
      if (grp.users.length > 0) {
        groups.push(grp);
      }
    }
    return new ApiResult<ReactionUserGroup[]>(true, groups, res.status);
  }

  static async fetchAllCommunityBadges(): Promise<ApiResult<GrantedBadgeItem[]>> {
    return DiscourseClient.fetchUserBadges('');
  }

  static generateCrossDeviceQrUri(username: string): Promise<ApiResult<string>> {
    return AuthExchangeService.generateCrossDeviceQrUri(username);
  }

  static exchangeUserApiKeyOtp(
    otp: string,
    apiKey: string = '',
    expectedUsername: string = ''
  ): Promise<ApiResult<CurrentUserProfile>> {
    return AuthExchangeService.exchangeUserApiKeyOtp(otp, apiKey, expectedUsername);
  }

  static redeemQrLogin(payload: QrLoginPayload): Promise<ApiResult<CurrentUserProfile>> {
    return AuthExchangeService.redeemQrLogin(payload);
  }

  private static parseJsonObject(raw: string): Record<string, Object> | null {
    return DiscourseMappers.parseJsonObject(raw);
  }

  private static async searchDirectoryUsersSilent(term: string, limit: number): Promise<TopicUser[]> {
    const result: ApiResult<GlobalSearchBundle> = await DiscourseClient.searchDirectoryUsers(term, limit, false);
    return result.data?.users ?? [];
  }

  // Combined search can ignore directory failures. The user tab needs a retry/verify state.
  static searchDirectoryUsers(
    term: string,
    limit: number = 20,
    surfaceChallenge: boolean = false
  ): Promise<ApiResult<GlobalSearchBundle>> {
    return SearchService.searchDirectoryUsers(
      term,
      limit,
      (op: string, params: Record<string, Object>) => DiscourseClient.callDiscourse(op, params),
      surfaceChallenge
    );
  }

  private static extractErrorMessage(resp: BridgeHttpResponse): string {
    return DiscourseMappers.extractErrorMessage(resp);
  }

  private static mapCurrentUser(rec: Record<string, Object>): CurrentUserProfile {
    return DiscourseMappers.mapCurrentUser(rec);
  }

  private static mapCategory(rec: Record<string, Object>): CategoryMeta {
    return DiscourseMappers.mapCategory(rec);
  }

  private static parseTagNames(raw: Object | null | undefined): string[] {
    return DiscourseMappers.parseTagNames(raw);
  }

  private static normalizeTagList(tags: string[]): string[] {
    return DiscourseMappers.normalizeTagList(tags);
  }
}
