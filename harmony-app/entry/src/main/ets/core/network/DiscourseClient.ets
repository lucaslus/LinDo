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
  parseChatMessages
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
import { NetworkPolicyEngine } from './NetworkPolicyEngine';
import { BridgeHttpResponse, WebBridgeContract } from './WebBridgeContract';

export interface TimingsSendResult {
  ok: boolean;
  rateLimited: boolean;
  challengeRequired: boolean;
  retryAfterMs: number;
  transientError: boolean;
}

export class RawPostEditSnapshot {
  raw: string = '';
  postNumber: number = 0;
  topicId: number = 0;

  constructor(raw: string = '', postNumber: number = 0, topicId: number = 0) {
    this.raw = raw;
    this.postNumber = postNumber;
    this.topicId = topicId;
  }
}

export class UserSummaryStats {
  daysVisited: number = 0;
  timeReadSecs: number = 0;
  topicsEntered: number = 0;
  postsReadCount: number = 0;
  likesReceived: number = 0;
  likesGiven: number = 0;
  topicCount: number = 0;
  postCount: number = 0;
  solvedCount: number = 0;
}

export class ApiResult<T> {
  ok: boolean;
  data: T | null;
  status: number;
  errorMessage: string;
  challengeRequired: boolean;
  authRequired: boolean;

  constructor(
    ok: boolean,
    data: T | null,
    status: number,
    errorMessage: string = '',
    challengeRequired: boolean = false,
    authRequired: boolean = false
  ) {
    this.ok = ok;
    this.data = data;
    this.status = status;
    this.errorMessage = errorMessage;
    this.challengeRequired = challengeRequired;
    this.authRequired = authRequired;
  }
}

export class DraftLookup {
  sequence: number = 0;
  item: CloudDraftItem | null = null;
}

export class FeedPageResult {
  topics: TopicSummary[] = [];
  hasMore: boolean = false;
  nextPage: number = 0;
}

export class NotificationPageResult {
  items: NotificationItem[] = [];
  nextPageUrl: string = '';
}

export class GlobalSearchBundle {
  users: TopicUser[] = [];
  tags: string[] = [];
  tagItems: SearchTagItem[] = [];
  hits: SearchHitItem[] = [];
  hasMorePosts: boolean = false;
}

export class UploadMediaResult {
  uploadId: number = 0;
  shortUrl: string = '';
  url: string = '';
  originalFilename: string = '';
  width: number = 0;
  height: number = 0;
  humanFilesize: string = '';
}

class CustomRangeTopCacheEntry {
  cachedAtMs: number;
  page: FeedPageResult;

  constructor(cachedAtMs: number, page: FeedPageResult) {
    this.cachedAtMs = cachedAtMs;
    this.page = page;
  }
}

export function buildCustomRangeTopSearchQuery(
  afterDate: string,
  beforeDate: string,
  orderBy: string = 'likes',
  categorySlug: string = '',
  tag: string = ''
): string {
  if (LindoCoreSyncDispatcher.hasInvoker()) {
    return LindoDiscourseClient.buildCustomRangeQuery(afterDate, beforeDate, orderBy, categorySlug, tag);
  }
  const isoRe: RegExp = /^\d{4}-\d{2}-\d{2}$/;
  const cleanAfter: string = afterDate.trim();
  const cleanBefore: string = beforeDate.trim();
  if (!isoRe.test(cleanAfter) || !isoRe.test(cleanBefore)) {
    throw new Error('日期格式需为 YYYY-MM-DD');
  }
  const effectiveAfter: string = cleanAfter <= cleanBefore ? cleanAfter : cleanBefore;
  const effectiveBefore: string = cleanAfter <= cleanBefore ? cleanBefore : cleanAfter;
  const rawOrder: string = orderBy.trim().toLowerCase();
  const cleanOrder: string = (rawOrder === 'views' || rawOrder === 'posts') ? rawOrder : 'likes';
  let out: string = 'in:first after:' + effectiveAfter + ' before:' + effectiveBefore + ' order:' + cleanOrder;
  const cat: string = categorySlug.trim().replace(/^\/+|\/+$/g, '');
  if (cat.length > 0) {
    out += ' category:' + cat;
  }
  const cleanTag: string = tag.trim().replace(/^#+/, '').trim();
  if (cleanTag.length > 0) {
    out += ' tags:' + cleanTag;
  }
  return out;
}

/**
 * LINUX DO / Discourse API 客户端（全链路经 `ArkWebApiBridge` 同源发出）。
 */
export class TagChoices {
  browseOptions: SearchTagItem[] = [];
  tags: string[] = [];
  disabled: string[] = [];
  disabledReasons: string[] = [];
  requiredGroup: string = '';
  forbiddenMessage: string = '';
  maxTags: number = 5;

  ruleHint(): string {
    if (this.forbiddenMessage.length > 0) {
      return this.forbiddenMessage;
    }
    return this.requiredGroup.length > 0 ? '请从「' + this.requiredGroup + '」选择必填标签' : '';
  }
}

class SearchEntry<T> {
  value: T;
  expires: number;

  constructor(value: T, ttl: number) {
    this.value = value;
    this.expires = Date.now() + ttl;
  }
}

class SearchCache<T> {
  private entries: Map<string, SearchEntry<T>> = new Map<string, SearchEntry<T>>();

  get(key: string): T | undefined {
    const entry = this.entries.get(key);
    if (entry && entry.expires > Date.now()) {
      return entry.value;
    }
    this.entries.delete(key);
    return undefined;
  }

  put(key: string, value: T, ttl: number): void {
    if (this.entries.size >= 40) {
      const oldest = this.entries.keys().next();
      if (!oldest.done) {
        this.entries.delete(oldest.value);
      }
    }
    this.entries.set(key, new SearchEntry<T>(value, ttl));
  }

  clear(): void {
    this.entries.clear();
  }
}

export class DiscourseClient {
  private static readonly tagPermissions = new SearchCache<boolean>();
  private static readonly tagSearchCache = new SearchCache<TagChoices>();
  private static readonly searchPostCache = new SearchCache<PostItem>();
  private static readonly fullSearchCache = new SearchCache<GlobalSearchBundle>();
  private static readonly readHistoryPageZero = new SearchCache<FeedPageResult>();
  private static readonly pendingReadHistory = new Map<string, Promise<ApiResult<FeedPageResult>>>();
  private static readonly BASE_URL: string = 'https://linux.do';
  private static readonly MAX_LOCAL_READ_NOTIF_IDS: number = 1000;
  private static readonly MAX_USER_AVATAR_CACHE: number = 500;
  private static readonly MAX_TOPIC_BOOKMARK_CACHE: number = 300;
  private static readonly MAX_SINGLE_POST_CACHE: number = 500;
  private static readonly MAX_CUSTOM_TOP_CACHE: number = 60;
  private static readonly CUSTOM_TOP_RANGE_CACHE_TTL_MS: number = 5 * 60_000;
  private static readonly MAX_NO_AVATAR_CACHE: number = 256;
  private static readonly MAX_SHORT_URL_CACHE: number = 400;
  private static readonly SHORT_UPLOAD_PATH_RE: RegExp =
    /^https?:\/\/(?:www\.)?linux\.do\/uploads\/short-url\/([A-Za-z0-9_.-]+)(?:[?#].*)?$/i;
  private static readonly SHORT_UPLOAD_TOKEN_RE: RegExp = /^[A-Za-z0-9_.-]+$/;
  private static readonly NO_AVATAR_TTL_MS: number = 8_000;
  private static readonly MAX_AVATAR_CONCURRENCY: number = 2;
  public static readonly AUTHOR_FEEDBACK_USERNAME: string = 'jedilus';
  private static readonly DOTTED_I18N_KEY_RE: RegExp = /^[a-z0-9_]+(?:\.[a-z0-9_]+)+$/i;
  private static readonly POST_FLOOR_READABLE_NOTIF_TYPES: Set<number> = new Set<number>([
    1, 2, 3, 6, 9, 15, 17, 36, 37, 38, 801, 802
  ]);
  private static readonly CONSOLIDATED_NOTIF_ACTOR_RE: RegExp =
    /^(\d+)\s*(?:个|条|位|次)?\s*(?:新)?(?:回复|消息|用户|人|发言|赞|replies|users|messages|notifications).*$/i;
  private static categoryCache: Map<number, CategoryMeta> = new Map<number, CategoryMeta>();
  private static followFeedCursors: Map<string, string> = new Map<string, string>();
  private static userAvatarCache: Map<string, string> = new Map<string, string>();
  private static inFlightAvatarJobs: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static avatarActivePermits: number = 0;
  private static avatarPermitWaiters: Array<() => void> = [];
  private static noAvatarUntil: Map<string, number> = new Map<string, number>();
  private static uploadShortUrlCache: Map<string, string> = new Map<string, string>();
  private static inFlightShortUrlLookups: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static topicBookmarkIdCache: Map<number, number> = new Map<number, number>();
  private static singlePostByFloorCache: Map<string, PostItem> = new Map<string, PostItem>();
  private static customRangeTopCache: Map<string, CustomRangeTopCacheEntry> = new Map<string, CustomRangeTopCacheEntry>();
  private static locallyReadNotifIds: Set<number> = new Set<number>();
  private static pendingMarkReadQueue: number[] = [];
  private static pendingMarkReadSet: Set<number> = new Set<number>();
  private static markReadDraining: boolean = false;
  private static markReadNotBefore: number = 0;
  private static markReadTimer: number = -1;
  private static markReadEpoch: number = 0;
  private static topicReadFloorListener: ((topicId: number, maxFloor: number) => void) | null = null;
  private static base64Helper: util.Base64Helper = new util.Base64Helper();

  static setTopicReadFloorListener(listener: ((topicId: number, maxFloor: number) => void) | null): void {
    DiscourseClient.topicReadFloorListener = listener;
  }

  static getCachedTopicBookmarkId(topicId: number): number {
    return DiscourseClient.topicBookmarkIdCache.get(topicId) ?? 0;
  }

  private static putTopicBookmarkId(topicId: number, bookmarkId: number): void {
    if (topicId <= 0 || bookmarkId <= 0) {
      return;
    }
    if (DiscourseClient.topicBookmarkIdCache.has(topicId)) {
      DiscourseClient.topicBookmarkIdCache.delete(topicId);
    } else if (DiscourseClient.topicBookmarkIdCache.size >= DiscourseClient.MAX_TOPIC_BOOKMARK_CACHE) {
      const oldest: number | undefined = DiscourseClient.topicBookmarkIdCache.keys().next().value;
      if (oldest !== undefined) {
        DiscourseClient.topicBookmarkIdCache.delete(oldest);
      }
    }
    DiscourseClient.topicBookmarkIdCache.set(topicId, bookmarkId);
  }

  private static removeTopicBookmarkIdByBookmarkId(bookmarkId: number): void {
    if (bookmarkId <= 0) {
      return;
    }
    const keysToDelete: number[] = [];
    DiscourseClient.topicBookmarkIdCache.forEach((val: number, key: number) => {
      if (val === bookmarkId) {
        keysToDelete.push(key);
      }
    });
    for (let i = 0; i < keysToDelete.length; i++) {
      DiscourseClient.topicBookmarkIdCache.delete(keysToDelete[i]);
    }
  }

  static clearAccountScopedCaches(): void {
    DiscourseClient.tagPermissions.clear();
    DiscourseClient.tagSearchCache.clear();
    DiscourseClient.fullSearchCache.clear();
    DiscourseClient.readHistoryPageZero.clear();
    DiscourseClient.pendingReadHistory.clear();
    DiscourseClient.searchPostCache.clear();
    DiscourseClient.categoryCache.clear();
    DiscourseClient.followFeedCursors.clear();
    DiscourseClient.topicBookmarkIdCache.clear();
    DiscourseClient.singlePostByFloorCache.clear();
    DiscourseClient.customRangeTopCache.clear();
    DiscourseClient.noAvatarUntil.clear();
    DiscourseClient.locallyReadNotifIds.clear();
    DiscourseClient.pendingMarkReadQueue = [];
    DiscourseClient.pendingMarkReadSet.clear();
    DiscourseClient.markReadEpoch += 1;
    DiscourseClient.markReadNotBefore = 0;
    if (DiscourseClient.markReadTimer >= 0) {
      clearTimeout(DiscourseClient.markReadTimer);
      DiscourseClient.markReadTimer = -1;
    }
    ChatRuntimeStore.clear();
  }

  private static putSinglePostCache(topicId: number, post: PostItem): void {
    if (topicId <= 0 || post.postNumber <= 0) {
      return;
    }
    const key: string = topicId.toString() + ':' + post.postNumber.toString();
    if (DiscourseClient.singlePostByFloorCache.has(key)) {
      DiscourseClient.singlePostByFloorCache.delete(key);
    } else if (DiscourseClient.singlePostByFloorCache.size >= DiscourseClient.MAX_SINGLE_POST_CACHE) {
      const oldest: string | undefined = DiscourseClient.singlePostByFloorCache.keys().next().value;
      if (oldest !== undefined) {
        DiscourseClient.singlePostByFloorCache.delete(oldest);
      }
    }
    DiscourseClient.singlePostByFloorCache.set(key, post);
  }

  static getCachedSinglePostByNumber(topicId: number, postNumber: number): PostItem | null {
    if (topicId <= 0 || postNumber <= 0) {
      return null;
    }
    return DiscourseClient.singlePostByFloorCache.get(topicId.toString() + ':' + postNumber.toString()) ?? null;
  }

  private static cleanAvatarUsername(username: string): string {
    const trimmed: string = username.trim();
    return trimmed.startsWith('@') ? trimmed.slice(1).trim() : trimmed;
  }

  static cacheUserAvatar(username: string, avatarTemplate: string): void {
    const key: string = DiscourseClient.cleanAvatarUsername(username).toLowerCase();
    const tpl: string = avatarTemplate.trim();
    if (key.length === 0 || tpl.length === 0 || key === 'system' || key === 'linux do') {
      return;
    }
    if (DiscourseClient.userAvatarCache.has(key)) {
      DiscourseClient.userAvatarCache.delete(key);
    } else if (DiscourseClient.userAvatarCache.size >= DiscourseClient.MAX_USER_AVATAR_CACHE) {
      const oldestKey: string | undefined = DiscourseClient.userAvatarCache.keys().next().value;
      if (oldestKey !== undefined) {
        DiscourseClient.userAvatarCache.delete(oldestKey);
      }
    }
    DiscourseClient.userAvatarCache.set(key, tpl);
  }

  static getCachedUserAvatar(username: string): string {
    const key: string = DiscourseClient.cleanAvatarUsername(username).toLowerCase();
    if (key.length === 0) {
      return '';
    }
    return DiscourseClient.userAvatarCache.get(key) ?? '';
  }

  private static extractUsernameFromAvatarTemplate(tpl: string): string {
    const clean: string = tpl.trim();
    if (clean.length === 0) {
      return '';
    }
    const m: RegExpExecArray | null = /\/user_avatar\/[^/]+\/([^/]+)\//i.exec(clean);
    if (m === null) {
      return '';
    }
    const candidate: string = (m[1] ?? '').trim();
    return candidate.length > 0 ? candidate : '';
  }

  private static markNoAvatarNegative(key: string, nowMs: number): void {
    if (DiscourseClient.noAvatarUntil.has(key)) {
      DiscourseClient.noAvatarUntil.delete(key);
    } else if (DiscourseClient.noAvatarUntil.size >= DiscourseClient.MAX_NO_AVATAR_CACHE) {
      const oldest: string | undefined = DiscourseClient.noAvatarUntil.keys().next().value;
      if (oldest !== undefined) {
        DiscourseClient.noAvatarUntil.delete(oldest);
      }
    }
    DiscourseClient.noAvatarUntil.set(key, nowMs + DiscourseClient.NO_AVATAR_TTL_MS);
  }

  private static acquireAvatarPermit(): Promise<void> {
    if (DiscourseClient.avatarActivePermits < DiscourseClient.MAX_AVATAR_CONCURRENCY) {
      DiscourseClient.avatarActivePermits += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      DiscourseClient.avatarPermitWaiters.push(() => {
        DiscourseClient.avatarActivePermits += 1;
        resolve();
      });
    });
  }

  private static releaseAvatarPermit(): void {
    DiscourseClient.avatarActivePermits = Math.max(0, DiscourseClient.avatarActivePermits - 1);
    if (
      DiscourseClient.avatarActivePermits < DiscourseClient.MAX_AVATAR_CONCURRENCY &&
      DiscourseClient.avatarPermitWaiters.length > 0
    ) {
      const next: (() => void) | undefined = DiscourseClient.avatarPermitWaiters.shift();
      if (next !== undefined) {
        next();
      }
    }
  }

  static normalizeShortUploadKey(rawUrl: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoDiscourseClient.normalizeShortUploadKey(rawUrl);
    }
    const trimmed: string = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.toLowerCase().startsWith('upload://')) {
      const cleanToken: string = trimmed.slice('upload://'.length).replace(/^\/+/, '').split('?')[0].split('#')[0];
      return DiscourseClient.SHORT_UPLOAD_TOKEN_RE.test(cleanToken) ? ('upload://' + cleanToken) : '';
    }
    const m: RegExpExecArray | null = DiscourseClient.SHORT_UPLOAD_PATH_RE.exec(trimmed);
    if (m === null) {
      return '';
    }
    return 'upload://' + (m[1] ?? '');
  }

  private static resolveUploadTargetUrl(rawTarget: string): string {
    const t: string = rawTarget.trim();
    if (t.length === 0) {
      return '';
    }
    if (t.startsWith('//')) {
      return 'https:' + t;
    }
    if (t.startsWith('/')) {
      return DiscourseClient.BASE_URL + t;
    }
    if (/^http:\/\/(?:www\.)?linux\.do\//i.test(t)) {
      return t.replace(/^http:\/\//i, 'https://');
    }
    return t;
  }

  private static putBoundedShortUrl(shortKey: string, fullUrl: string): void {
    if (shortKey.length === 0 || fullUrl.length === 0) {
      return;
    }
    if (DiscourseClient.uploadShortUrlCache.has(shortKey)) {
      DiscourseClient.uploadShortUrlCache.delete(shortKey);
    } else if (DiscourseClient.uploadShortUrlCache.size >= DiscourseClient.MAX_SHORT_URL_CACHE) {
      const oldest: string | undefined = DiscourseClient.uploadShortUrlCache.keys().next().value;
      if (oldest !== undefined) {
        DiscourseClient.uploadShortUrlCache.delete(oldest);
      }
    }
    DiscourseClient.uploadShortUrlCache.set(shortKey, fullUrl);
  }

  static async resolveUploadShortUrl(rawUrl: string): Promise<string> {
    const shortKey: string = DiscourseClient.normalizeShortUploadKey(rawUrl);
    if (shortKey.length === 0) {
      return '';
    }
    const cached: string | undefined = DiscourseClient.uploadShortUrlCache.get(shortKey);
    if (cached !== undefined && cached.length > 0) {
      return cached;
    }
    const nowMs: number = Date.now();
    if (
      !ArkWebApiBridge.shared().hasAuthCookie() ||
      NetworkPolicyEngine.getServerRateLimitRemainingMs(nowMs) > 0 ||
      NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(nowMs) ||
      DiscourseClient.getCfBlockUntilMs() > nowMs ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      ArkWebApiBridge.shared().isVerifyingOrHasInFlightForeground()
    ) {
      return '';
    }
    const existing: Promise<string> | undefined = DiscourseClient.inFlightShortUrlLookups.get(shortKey);
    if (existing !== undefined) {
      return existing;
    }
    const expectedGen: number = ArkWebApiBridge.shared().getSessionGen();
    const job: Promise<string> = (async (): Promise<string> => {
      try {
        const hdrs: Map<string, string> = new Map<string, string>();
        hdrs.set('Discourse-Background', 'true');
        hdrs.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
        const body: string = encodeURIComponent('short_urls[0]') + '=' + encodeURIComponent(shortKey);
        const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
          DiscourseClient.BASE_URL + '/uploads/lookup-urls',
          'POST',
          hdrs,
          body,
          true,
          DiscourseClient.BASE_URL + '/',
          { singleAttempt: true }
        );
        if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
          return '';
        }
        const trimmedBody: string = resp.body.trim();
        let rows: Object[] = [];
        if (trimmedBody.startsWith('[')) {
          rows = asArray(JSON.parse(trimmedBody) as Object);
        } else if (trimmedBody.startsWith('{')) {
          const obj: Record<string, Object> | null = DiscourseClient.parseJsonObject(trimmedBody);
          rows = asArray(obj !== null ? obj['uploads'] : null);
        }
        let resolvedForCaller: string = '';
        for (let i = 0; i < rows.length; i++) {
          const item: Record<string, Object> | null = asRecord(rows[i]);
          if (item === null) {
            continue;
          }
          const sUrl: string = readStr(item, 'short_url', '').trim();
          const rawTarget: string = readStr(item, 'url', '').trim();
          if (
            sUrl.toLowerCase().startsWith('upload://') &&
            rawTarget.length > 0 &&
            !rawTarget.toLowerCase().includes('/uploads/short-url/')
          ) {
            const fullUrl: string = DiscourseClient.resolveUploadTargetUrl(rawTarget);
            if (fullUrl.length > 0 && ArkWebApiBridge.shared().getSessionGen() === expectedGen) {
              DiscourseClient.putBoundedShortUrl(sUrl, fullUrl);
              if (sUrl === shortKey) {
                resolvedForCaller = fullUrl;
              }
            }
          }
        }
        return resolvedForCaller;
      } catch (_err) {
        return '';
      }
    })().finally(() => {
      if (DiscourseClient.inFlightShortUrlLookups.get(shortKey) === job) {
        DiscourseClient.inFlightShortUrlLookups.delete(shortKey);
      }
    });
    DiscourseClient.inFlightShortUrlLookups.set(shortKey, job);
    return job;
  }

  static async resolveUserAvatarTemplate(username: string): Promise<string> {
    const clean: string = DiscourseClient.cleanAvatarUsername(username);
    const key: string = clean.toLowerCase();
    if (clean.length === 0 || key === 'l' || key === '楼层' || key === 'linuxdo' || key === 'linux_do' ||
      key === 'discobot' || key === 'linuxdo_user' || key === 'system' || key === 'linux do' ||
      key.startsWith('user_')) {
      return '';
    }
    const cached: string = DiscourseClient.getCachedUserAvatar(clean);
    if (cached.length > 0) {
      return cached;
    }
    const nowMs: number = Date.now();
    const negUntil: number | undefined = DiscourseClient.noAvatarUntil.get(key);
    if (negUntil !== undefined) {
      if (nowMs < negUntil) {
        return '';
      }
      DiscourseClient.noAvatarUntil.delete(key);
    }
    const existingJob: Promise<string> | undefined = DiscourseClient.inFlightAvatarJobs.get(key);
    if (existingJob !== undefined) {
      return existingJob;
    }
    const job: Promise<string> = (async (): Promise<string> => {
      await DiscourseClient.acquireAvatarPermit();
      try {
        const hitAfterWait: string = DiscourseClient.getCachedUserAvatar(clean);
        if (hitAfterWait.length > 0) {
          return hitAfterWait;
        }
        const encoded: string = encodeURIComponent(clean);
        const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
        const cardResp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
          DiscourseClient.BASE_URL + '/u/' + encoded + '/card.json',
          bgHeaders,
          true
        );
        let resp: BridgeHttpResponse = cardResp;
        if (cardResp.status === 404) {
          resp = await DiscourseClient.executeReadHttp(
            DiscourseClient.BASE_URL + '/u/' + encoded + '.json',
            bgHeaders,
            true
          );
        }
        if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
          return '';
        }
        const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
        const uRec: Record<string, Object> | null = asRecord(root !== null ? root['user'] : null);
        const tpl: string = readStr(uRec, 'avatar_template', '').trim();
        if (tpl.length > 0) {
          DiscourseClient.noAvatarUntil.delete(key);
          DiscourseClient.cacheUserAvatar(clean, tpl);
          return tpl;
        }
        DiscourseClient.markNoAvatarNegative(key, Date.now());
        return '';
      } finally {
        DiscourseClient.releaseAvatarPermit();
      }
    })().finally(() => {
      DiscourseClient.inFlightAvatarJobs.delete(key);
    });
    DiscourseClient.inFlightAvatarJobs.set(key, job);
    return job;
  }

  private static addBoundedLocalReadNotifId(id: number): boolean {
    if (id <= 0) {
      return false;
    }
    if (DiscourseClient.locallyReadNotifIds.has(id)) {
      return false;
    }
    DiscourseClient.locallyReadNotifIds.add(id);
    while (DiscourseClient.locallyReadNotifIds.size > DiscourseClient.MAX_LOCAL_READ_NOTIF_IDS) {
      const oldest: number | undefined = DiscourseClient.locallyReadNotifIds.values().next().value;
      if (oldest === undefined) {
        break;
      }
      DiscourseClient.locallyReadNotifIds.delete(oldest);
    }
    return true;
  }

  static acknowledgeLocalNotificationRead(notificationId: number): void {
    DiscourseClient.addBoundedLocalReadNotifId(notificationId);
  }

  static acknowledgeAllNotificationsRead(knownIds: number[]): void {
    for (let i = 0; i < knownIds.length; i++) {
      DiscourseClient.addBoundedLocalReadNotifId(knownIds[i]);
    }
  }

  static isLocallyReadNotification(notificationId: number): boolean {
    return notificationId > 0 && DiscourseClient.locallyReadNotifIds.has(notificationId);
  }

  static isNotificationAutoReadableByFloor(item: NotificationItem): boolean {
    return item.topicId > 0 &&
      item.postNumber > 0 &&
      item.count <= 1 &&
      DiscourseClient.POST_FLOOR_READABLE_NOTIF_TYPES.has(item.notificationType);
  }

  static enqueueAutoMarkNotificationRead(notificationId: number): void {
    if (notificationId <= 0 || DiscourseClient.pendingMarkReadSet.has(notificationId)) {
      return;
    }
    if (DiscourseClient.pendingMarkReadQueue.length >= 60) {
      return;
    }
    DiscourseClient.pendingMarkReadSet.add(notificationId);
    DiscourseClient.pendingMarkReadQueue.push(notificationId);
    if (!DiscourseClient.markReadDraining) {
      DiscourseClient.drainPendingMarkReadQueue();
    }
  }

  static resumeNotificationReads(): void {
    if (DiscourseClient.pendingMarkReadQueue.length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
      DiscourseClient.drainPendingMarkReadQueue();
    }
  }

  private static pendingReadDelay(): number {
    const bridge: ArkWebApiBridge = ArkWebApiBridge.shared();
    return Math.max(0, DiscourseClient.markReadNotBefore - Date.now(),
      NetworkPolicyEngine.getServerRateLimitRemainingMs(),
      NetworkPolicyEngine.getBackgroundReadWaitRemainingMs(), bridge.getPostVerifyBackgroundQuietRemainingMs(),
      bridge.getBackgroundChallengeCooldownUntilMs() - Date.now());
  }

  private static async drainPendingMarkReadQueue(): Promise<void> {
    if (DiscourseClient.markReadDraining || DiscourseClient.pendingMarkReadQueue.length === 0 ||
      !ArkWebApiBridge.shared().isAppInForeground()) {
      return;
    }
    if (DiscourseClient.markReadTimer >= 0) {
      clearTimeout(DiscourseClient.markReadTimer);
      DiscourseClient.markReadTimer = -1;
    }
    DiscourseClient.markReadDraining = true;
    const epoch: number = DiscourseClient.markReadEpoch;
    let retryDelay: number = 350;
    try {
      if (DiscourseClient.pendingReadDelay() > 0 || NetworkPolicyEngine.shouldBlockBackgroundForRateLimit() ||
        ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive()) {
        retryDelay = 3000;
        return;
      }
      const id: number = DiscourseClient.pendingMarkReadQueue[0];
      const res: ApiResult<boolean> = await DiscourseClient.markNotificationRead(id, true);
      if (epoch !== DiscourseClient.markReadEpoch) {
        return;
      }
      if (!res.ok && (res.challengeRequired || res.status === 429 || res.status === 0 || res.status >= 500)) {
        retryDelay = 15000;
        DiscourseClient.markReadNotBefore = Date.now() + retryDelay;
        return;
      }
      DiscourseClient.pendingMarkReadQueue.shift();
      DiscourseClient.pendingMarkReadSet.delete(id);
      if (!res.ok) {
        DiscourseClient.locallyReadNotifIds.delete(id);
      }
    } finally {
      DiscourseClient.markReadDraining = false;
      if (DiscourseClient.pendingMarkReadQueue.length > 0 && ArkWebApiBridge.shared().isAppInForeground()) {
        DiscourseClient.markReadTimer = setTimeout(() => {
          DiscourseClient.markReadTimer = -1;
          DiscourseClient.drainPendingMarkReadQueue();
        }, Math.max(retryDelay, DiscourseClient.pendingReadDelay() + 100));
      }
    }
  }

  static overlayNotificationReadStates(
    items: NotificationItem[],
    confirmedFloorMap: Map<number, number>
  ): NotificationItem[] {
    if (items.length === 0) {
      return items;
    }
    if (DiscourseClient.pendingMarkReadQueue.length > 0 && DiscourseClient.pendingReadDelay() === 0) {
      DiscourseClient.drainPendingMarkReadQueue();
    }
    const out: NotificationItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: NotificationItem = items[i];
      if (item.read) {
        out.push(item);
        continue;
      }
      const readLocally: boolean = DiscourseClient.locallyReadNotifIds.has(item.id);
      const confirmedFloor: number = confirmedFloorMap.get(item.topicId) ?? 0;
      const readByFloor: boolean = DiscourseClient.isNotificationAutoReadableByFloor(item) &&
        confirmedFloor >= item.postNumber;
      if (readLocally || readByFloor) {
        const newlyAdded: boolean = DiscourseClient.addBoundedLocalReadNotifId(item.id);
        if (readByFloor && newlyAdded) {
          DiscourseClient.enqueueAutoMarkNotificationRead(item.id);
        }
        const clone: NotificationItem = new NotificationItem();
        clone.id = item.id;
        clone.notificationType = item.notificationType;
        clone.read = true;
        clone.createdAtIso = item.createdAtIso;
        clone.topicId = item.topicId;
        clone.postNumber = item.postNumber;
        clone.slug = item.slug;
        clone.fancyTitle = item.fancyTitle;
        clone.actorUsername = item.actorUsername;
        clone.actingAvatarTemplate = item.actingAvatarTemplate;
        clone.displayExcerpt = item.displayExcerpt;
        clone.reactionIcon = item.reactionIcon;
        clone.count = item.count;
        clone.badgeId = item.badgeId;
        clone.badgeName = item.badgeName;
        clone.chatChannelId = item.chatChannelId;
        clone.chatMessageId = item.chatMessageId;
        clone.groupName = item.groupName;
        clone.customActionLabel = item.customActionLabel;
        out.push(clone);
      } else {
        out.push(item);
      }
    }
    return out;
  }

  static resolveAuthoritativeUnreadCount(
    pageZeroItems: NotificationItem[],
    previousCachedCount: number,
    pageSizeLimit: number = 60
  ): number {
    let pageUnread: number = 0;
    for (let i = 0; i < pageZeroItems.length; i++) {
      if (!pageZeroItems[i].read) {
        pageUnread += 1;
      }
    }
    if (pageZeroItems.length < pageSizeLimit || pageUnread < pageZeroItems.length) {
      return pageUnread;
    }
    return Math.max(Math.max(0, previousCachedCount), pageUnread);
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
   * 手动测试当前网络与论坛连通性（对齐 Android v1.1.61 `testForumConnection`）。
   */
  static async testForumConnection(): Promise<ApiResult<string>> {
    const hdrs: Map<string, string> = new Map<string, string>([['Cache-Control', 'no-cache']]);
    const timeoutPromise: Promise<BridgeHttpResponse | null> = new Promise<BridgeHttpResponse | null>(
      (resolve: (v: BridgeHttpResponse | null) => void) => {
        setTimeout(() => resolve(null), 15_000);
      }
    );
    const reqPromise: Promise<BridgeHttpResponse | null> = ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/about.json',
      'GET',
      hdrs,
      '',
      false
    ).catch((): BridgeHttpResponse | null => null);
    const resp: BridgeHttpResponse | null = await Promise.race([reqPromise, timeoutPromise]);
    if (resp === null || resp.status <= 0) {
      return new ApiResult<string>(false, '站点连接未完成，请检查当前网络', resp !== null ? resp.status : 0, '站点连接未完成，请检查当前网络');
    }
    if (resp.status === 429 && (resp.body.includes('"localCooldown":true') || resp.isPausedChallengeRead)) {
      return new ApiResult<string>(false, '请求暂缓，请在冷却结束后再试', 429, '请求暂缓，请在冷却结束后再试');
    }
    const challengeSuffix: string = resp.isCloudflareChallenge() ? ' · 当前请求需要验证' : '';
    const msg: string = '站点已响应 · HTTP ' + resp.status.toString() + challengeSuffix;
    return new ApiResult<string>(true, msg, resp.status, '', resp.isCloudflareChallenge(), false);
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
    if (rec === null) {
      return '';
    }
    const unicodeTitle: string = readStr(rec, 'unicode_title', '').trim();
    if (unicodeTitle.length > 0) {
      return stripHtmlToPlainText(unicodeTitle);
    }
    const rawTitle: string = readStr(rec, 'title', '').trim();
    if (rawTitle.length > 0) {
      return stripHtmlToPlainText(rawTitle);
    }
    return stripHtmlToPlainText(readStr(rec, 'fancy_title', ''));
  }

  private static collectBadgeDefinitions(raw: Object | undefined, out: Map<number, GrantedBadgeItem>): void {
    const records: Array<Record<string, Object>> = [];
    const arr: Object[] = asArray(raw);
    if (arr.length > 0) {
      for (let i = 0; i < arr.length; i++) {
        const bRec: Record<string, Object> | null = asRecord(arr[i]);
        if (bRec !== null) {
          records.push(bRec);
        }
      }
    } else {
      const obj: Record<string, Object> | null = asRecord(raw);
      if (obj !== null) {
        const keys: string[] = Object.keys(obj);
        for (let i = 0; i < keys.length; i++) {
          const bRec: Record<string, Object> | null = asRecord(obj[keys[i]]);
          if (bRec !== null) {
            records.push(bRec);
          }
        }
      }
    }
    for (let i = 0; i < records.length; i++) {
      const bRec: Record<string, Object> = records[i];
      const bid: number = readNum(bRec, 'id', 0);
      if (bid <= 0) {
        continue;
      }
      const gb: GrantedBadgeItem = new GrantedBadgeItem();
      gb.id = bid;
      gb.name = readStr(bRec, 'name', '');
      gb.description = stripHtmlToPlainText(readStr(bRec, 'description', ''));
      gb.longDescription = stripHtmlToPlainText(readStr(bRec, 'long_description', ''));
      gb.badgeTypeId = readNum(bRec, 'badge_type_id', 3);
      gb.badgeGroupingId = readNum(bRec, 'badge_grouping_id', 0);
      gb.allowTitle = readBool(bRec, 'allow_title', false);
      gb.imageUrl = readStr(bRec, 'image_url', '');
      gb.iconName = readStr(bRec, 'icon', '');
      out.set(bid, gb);
    }
  }

  private static mergeAuthorBadges(mapped: PostItem, fallbackBadges: GrantedBadgeItem[] | undefined): void {
    if (fallbackBadges === undefined || fallbackBadges.length === 0) {
      return;
    }
    if (mapped.authorBadges.length === 0) {
      mapped.authorBadges = fallbackBadges.slice();
      return;
    }
    const merged: GrantedBadgeItem[] = fallbackBadges.slice();
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < merged.length; i++) {
      seen.add(merged[i].id);
    }
    for (let i = 0; i < mapped.authorBadges.length; i++) {
      const b: GrantedBadgeItem = mapped.authorBadges[i];
      if (b.id > 0 && !seen.has(b.id)) {
        seen.add(b.id);
        merged.push(b);
      }
    }
    mapped.authorBadges = merged;
  }

  private static readTopicAuthorBadges(
    root: Record<string, Object>,
    postStream: Record<string, Object> | null
  ): Map<number, GrantedBadgeItem[]> {
    const result: Map<number, GrantedBadgeItem[]> = new Map<number, GrantedBadgeItem[]>();
    const defs: Map<number, GrantedBadgeItem> = new Map<number, GrantedBadgeItem>();
    DiscourseClient.collectBadgeDefinitions(root['badges'], defs);
    if (postStream !== null) {
      DiscourseClient.collectBadgeDefinitions(postStream['badges'], defs);
    }
    const payload: Record<string, Object> | null =
      asRecord(root['user_badges']) ?? asRecord(postStream !== null ? postStream['user_badges'] : null);
    if (payload === null) {
      return result;
    }
    DiscourseClient.collectBadgeDefinitions(payload['badges'], defs);
    if (defs.size === 0) {
      return result;
    }
    const userRecords: Array<Record<string, Object>> = [];
    const usersVal: Object | undefined = payload['users'];
    const usersArr: Object[] = asArray(usersVal);
    if (usersArr.length > 0) {
      for (let i = 0; i < usersArr.length; i++) {
        const ur: Record<string, Object> | null = asRecord(usersArr[i]);
        if (ur !== null) {
          userRecords.push(ur);
        }
      }
    } else {
      const usersObj: Record<string, Object> | null = asRecord(usersVal);
      if (usersObj !== null) {
        const keys: string[] = Object.keys(usersObj);
        for (let i = 0; i < keys.length; i++) {
          const ur: Record<string, Object> | null = asRecord(usersObj[keys[i]]);
          if (ur !== null) {
            userRecords.push(ur);
          }
        }
      }
    }
    for (let i = 0; i < userRecords.length; i++) {
      const ur: Record<string, Object> = userRecords[i];
      const uid: number = readNum(ur, 'id', 0);
      if (uid <= 0) {
        continue;
      }
      const ids: Object[] = asArray(ur['badge_ids']);
      const list: GrantedBadgeItem[] = [];
      const seenIds: Set<number> = new Set<number>();
      for (let j = 0; j < ids.length; j++) {
        const bid: number = Number(ids[j]);
        if (!Number.isFinite(bid) || bid <= 0 || seenIds.has(bid)) {
          continue;
        }
        const def: GrantedBadgeItem | undefined = defs.get(bid);
        if (def !== undefined) {
          seenIds.add(bid);
          list.push(def);
        }
      }
      if (list.length > 0) {
        let highestTrustId: number = 0;
        for (let j = 0; j < list.length; j++) {
          const b: GrantedBadgeItem = list[j];
          if (b.badgeGroupingId === 4 && b.id >= 1 && b.id <= 4 && b.id > highestTrustId) {
            highestTrustId = b.id;
          }
        }
        const filtered: GrantedBadgeItem[] = [];
        for (let j = 0; j < list.length; j++) {
          const b: GrantedBadgeItem = list[j];
          if (b.badgeGroupingId !== 4 || b.id < 1 || b.id > 4 || b.id === highestTrustId) {
            filtered.push(b);
          }
        }
        result.set(uid, filtered);
      }
    }
    return result;
  }

  static async fetchCurrentUser(): Promise<ApiResult<CurrentUserProfile>> {
    const bridge = ArkWebApiBridge.shared();
    const generation = bridge.getSessionGen();
    const initialToken = ArkWebApiBridge.extractCookieValue(bridge.readCookies(), '_t');
    let resp = await bridge.executeHttp(DiscourseClient.BASE_URL + '/session/current.json', 'GET');
    let result = DiscourseClient.parseCurrentUser(resp);

    // 冷启动未刷盘旧 SQLite `_t` 或刚轮换前驱 `_t` 遇到 401/404 时，尝试从独立持久化的 SessionStore/AssetStore 单次自愈救援
    if (result.authRequired && initialToken.length > 0 && generation === bridge.getSessionGen() && !bridge.isSigningIn()) {
      const preferredOwner: string = bridge.accountOwner() !== 'guest'
        ? bridge.accountOwner()
        : SessionStore.loadLastUsername();
      const rescued: boolean = await bridge.tryRecoverSessionWithFallbackCookie(generation, initialToken, preferredOwner);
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
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 404 || resp.loggedOutHeader.toLowerCase() === 'true') {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '当前未登录', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || root['current_user'] === undefined) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '暂时无法确认登录状态');
    }
    const userRec: Record<string, Object> | null = asRecord(root !== null ? root['current_user'] : null);
    if (userRec === null) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    const profile: CurrentUserProfile = DiscourseClient.mapCurrentUser(userRec);
    if (profile.id <= 0 || profile.username.length === 0 || profile.username.trim().toLowerCase() === 'linuxdo_user') {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    return new ApiResult<CurrentUserProfile>(true, profile, resp.status);
  }

  static async fetchCategories(isBackground: boolean = false): Promise<ApiResult<CategoryMeta[]>> {
    const hdrs: Map<string, string> | undefined = isBackground
      ? new Map<string, string>([['Discourse-Background', 'true']])
      : undefined;
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/categories.json?include_subcategories=true',
      hdrs,
      isBackground
    );
    if (resp.isPausedChallengeRead) {
      return new ApiResult<CategoryMeta[]>(false, null, resp.status, '站点正在限流检查，请稍后重试或去验证', true, false);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<CategoryMeta[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<CategoryMeta[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<CategoryMeta[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const listObj: Record<string, Object> | null = asRecord(root['category_list']);
    const rawCats: Object[] = asArray(listObj !== null ? listObj['categories'] : null);
    const result: CategoryMeta[] = [];
    for (let i = 0; i < rawCats.length; i++) {
      const catRec: Record<string, Object> | null = asRecord(rawCats[i]);
      if (catRec === null) {
        continue;
      }
      const meta: CategoryMeta = DiscourseClient.mapCategory(catRec);
      if (meta.id > 0) {
        const subs: Object[] = asArray(catRec['subcategory_list']);
        for (let j = 0; j < subs.length; j++) {
          const subRec: Record<string, Object> | null = asRecord(subs[j]);
          if (subRec !== null) {
            const subMeta: CategoryMeta = DiscourseClient.mapCategory(subRec);
            if (subMeta.id > 0) {
              subMeta.parentCategoryId = meta.id;
              DiscourseClient.categoryCache.set(subMeta.id, subMeta);
              meta.subcategories.push(subMeta);
            }
          }
        }
        DiscourseClient.categoryCache.set(meta.id, meta);
        result.push(meta);
      }
    }
    return new ApiResult<CategoryMeta[]>(true, result, resp.status);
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
    singleAttempt: boolean = false
  ): Promise<ApiResult<FeedPageResult>> {
    const cleanTag: string = tag.trim();
    const cleanPage: number = Math.max(0, page);
    const hdrs: Map<string, string> | undefined = isBackground ? new Map<string, string>([['Discourse-Background', 'true']]) : undefined;

    if (sort === 'follow') {
      const cleanUser: string = username.trim();
      if (cleanUser.length === 0 || cleanUser.toLowerCase() === 'linuxdo_user') {
        return new ApiResult<FeedPageResult>(false, null, 401, '该内容需要登录后查看', false, true);
      }
      const cursorPrefix: string = cleanUser.toLowerCase() + ':';
      let cursorQuery: string = '';
      if (cleanPage > 0) {
        const savedCursor: string | undefined = DiscourseClient.followFeedCursors.get(cursorPrefix + cleanPage.toString());
        if (savedCursor === undefined) {
          const emptyPage: FeedPageResult = new FeedPageResult();
          emptyPage.hasMore = false;
          emptyPage.nextPage = cleanPage + 1;
          return new ApiResult<FeedPageResult>(true, emptyPage, 200);
        }
        if (savedCursor.length > 0) {
          cursorQuery = '&created_before=' + encodeURIComponent(savedCursor);
        }
      }
      const encodedUser: string = encodeURIComponent(cleanUser);
      let resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
        DiscourseClient.BASE_URL + '/follow/posts/' + encodedUser + '.json?limit=30' + cursorQuery,
        hdrs,
        isBackground, '', singleAttempt
      );
      if (resp.status === 404 && !resp.isCloudflareChallenge()) {
        const offsetParam: string = cleanPage > 0 ? ('?offset=' + (cleanPage * 20).toString()) : '';
        resp = await DiscourseClient.executeReadHttp(
          DiscourseClient.BASE_URL + '/u/' + encodedUser + '/follow/feed.json' + offsetParam,
          hdrs,
          isBackground, '', singleAttempt
        );
        if (resp.status === 404 && !resp.isCloudflareChallenge()) {
          const pageQuery: string = cleanPage > 0 ? ('?no_definitions=true&page=' + cleanPage.toString()) : '?no_definitions=true';
          resp = await DiscourseClient.executeReadHttp(
            DiscourseClient.BASE_URL + '/follow.json' + pageQuery,
            hdrs,
            isBackground, '', singleAttempt
          );
        }
      }
      if (resp.isCloudflareChallenge()) {
        return new ApiResult<FeedPageResult>(false, null, resp.status, '需要完成站点安全验证', true, false);
      }
      if (resp.status === 401 || resp.status === 403) {
        const needsLogin: boolean = DiscourseClient.isUnauthenticated403(resp);
        return new ApiResult<FeedPageResult>(
          false,
          null,
          resp.status,
          needsLogin ? '该内容需要登录后查看' : DiscourseClient.extractErrorMessage(resp),
          false,
          needsLogin
        );
      }
      if (resp.status < 200 || resp.status >= 300) {
        return new ApiResult<FeedPageResult>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
      }
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      if (root === null) {
        return new ApiResult<FeedPageResult>(false, null, resp.status, '响应格式异常，请稍后重试');
      }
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
      const rawPosts: Object[] = asArray(root['posts']).length > 0 ? asArray(root['posts']) : asArray(root['feed']);
      if (rawPosts.length > 0 || root['posts'] !== undefined || root['feed'] !== undefined) {
        const extras: Record<string, Object> | null = asRecord(root['extras']);
        const hasMoreFlag: boolean = readBool(extras, 'has_more', false);
        let lastCreatedAt: string = '';
        if (rawPosts.length > 0) {
          const lastRec: Record<string, Object> | null = asRecord(rawPosts[rawPosts.length - 1]);
          lastCreatedAt = readStr(lastRec, 'created_at', '').trim();
        }
        const nextKey: string = cursorPrefix + (cleanPage + 1).toString();
        if (!isBackground) {
          if (hasMoreFlag && lastCreatedAt.length > 0) {
            DiscourseClient.followFeedCursors.set(nextKey, lastCreatedAt);
          } else {
            DiscourseClient.followFeedCursors.delete(nextKey);
          }
        }
        const topics: TopicSummary[] = DiscourseClient.parseFollowPostsToTopics(rawPosts, categoryId, cleanTag);
        const pageRes: FeedPageResult = new FeedPageResult();
        pageRes.topics = topics;
        pageRes.hasMore = hasMoreFlag && lastCreatedAt.length > 0;
        pageRes.nextPage = cleanPage + 1;
        return new ApiResult<FeedPageResult>(true, pageRes, resp.status);
      }
      const parsedTopicList: ApiResult<FeedPageResult> = DiscourseClient.parseTopicListResponse(resp, cleanPage);
      if (parsedTopicList.ok && parsedTopicList.data !== null) {
        if (!isBackground && parsedTopicList.data.hasMore) {
          DiscourseClient.followFeedCursors.set(cursorPrefix + (cleanPage + 1).toString(), '');
        }
        if (categoryId > 0 || cleanTag.length > 0) {
          const filtered: TopicSummary[] = [];
          const lowerTag: string = cleanTag.toLowerCase();
          for (let i = 0; i < parsedTopicList.data.topics.length; i++) {
            const item: TopicSummary = parsedTopicList.data.topics[i];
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
              filtered.push(item);
            }
          }
          parsedTopicList.data.topics = filtered;
        }
      }
      return parsedTopicList;
    }

    const sortSuffix: string = (sort === 'hot' || sort === 'top' || sort === 'new' || sort === 'unread')
      ? ('/l/' + sort + '.json')
      : '.json';

    let basePath: string = '';
    if (categoryId > 0) {
      const catMeta: CategoryMeta | undefined = DiscourseClient.categoryCache.get(categoryId);
      const effectiveSlug: string = categorySlug.trim().length > 0
        ? categorySlug.trim()
        : (catMeta !== undefined ? catMeta.slug : '');
      let catPrefix: string = 'c/' + categoryId.toString();
      if (catMeta !== undefined && catMeta.parentCategoryId > 0 && effectiveSlug.length > 0 && !effectiveSlug.includes('/')) {
        const parentMeta: CategoryMeta | undefined = DiscourseClient.categoryCache.get(catMeta.parentCategoryId);
        if (parentMeta !== undefined && parentMeta.slug.length > 0) {
          catPrefix = 'c/' + encodeURIComponent(parentMeta.slug) + '/' + encodeURIComponent(effectiveSlug) + '/' + categoryId.toString();
        } else {
          catPrefix = 'c/' + encodeURIComponent(effectiveSlug) + '/' + categoryId.toString();
        }
      } else if (effectiveSlug.length > 0) {
        catPrefix = 'c/' + encodeURIComponent(effectiveSlug) + '/' + categoryId.toString();
      }
      basePath = cleanTag.length > 0
        ? ('tags/' + catPrefix + '/' + encodeURIComponent(cleanTag) + sortSuffix)
        : (catPrefix + sortSuffix);
    } else if (cleanTag.length > 0) {
      basePath = 'tag/' + encodeURIComponent(cleanTag) + sortSuffix;
    } else if (sort === 'hot') {
      basePath = 'hot.json';
    } else if (sort === 'top') {
      basePath = 'top.json';
    } else if (sort === 'new') {
      basePath = 'new.json';
    } else if (sort === 'unread') {
      basePath = 'unread.json';
    } else {
      basePath = 'latest.json';
    }

    const queryParts: string[] = ['no_definitions=true'];
    if (sort === 'top') {
      queryParts.push('period=' + encodeURIComponent(period));
    }
    if (cleanPage > 0) {
      queryParts.push('page=' + cleanPage.toString());
    }
    const url: string = DiscourseClient.BASE_URL + '/' + basePath + '?' + queryParts.join('&');
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground, '', singleAttempt);
    return DiscourseClient.parseTopicListResponse(resp, cleanPage);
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
   * `LD-091` 自定义日期区间热榜：基于 `/search.json?q=in:first+after:...+before:...+order:...` 聚合，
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
    const endpoint: string = DiscourseClient.BASE_URL + '/search.json?q=' + encodeURIComponent(query) + '&page=' + safePage.toString();
    const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(endpoint, bgHeaders, true);
    if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge() || resp.isPausedChallengeRead) {
      const emptyPage: FeedPageResult = new FeedPageResult();
      emptyPage.nextPage = safePage + 1;
      emptyPage.hasMore = false;
      return new ApiResult<FeedPageResult>(true, emptyPage, 200);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<FeedPageResult>(true, new FeedPageResult(), 200);
    }
    const parsedPage: FeedPageResult = DiscourseClient.parseCustomRangeSearchIntoFeed(root, safePage);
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

  private static parseCustomRangeSearchIntoFeed(root: Record<string, Object>, safePage: number): FeedPageResult {
    const out: FeedPageResult = new FeedPageResult();
    out.nextPage = safePage + 1;
    const topicsMap: Map<number, Record<string, Object>> = new Map<number, Record<string, Object>>();
    const rawTopics: Object[] = asArray(root['topics']);
    for (let i = 0; i < rawTopics.length; i++) {
      const tObj: Record<string, Object> | null = asRecord(rawTopics[i]);
      const tid: number = readPositiveNum(tObj, 'id', 0);
      if (tObj !== null && tid > 0) {
        topicsMap.set(tid, tObj);
      }
    }
    const usersByName: Map<string, TopicUser> = new Map<string, TopicUser>();
    const rawUsers: Object[] = asArray(root['users']);
    for (let i = 0; i < rawUsers.length; i++) {
      const uObj: Record<string, Object> | null = asRecord(rawUsers[i]);
      if (uObj !== null) {
        const u: TopicUser = DiscourseClient.mapTopicUser(uObj);
        if (u.username.trim().length > 0) {
          if (u.avatarTemplate.length > 0) {
            DiscourseClient.cacheUserAvatar(u.username, u.avatarTemplate);
          }
          usersByName.set(u.username.trim().toLowerCase(), u);
        }
      }
    }
    const firstPostsByTopicId: Map<number, Record<string, Object>> = new Map<number, Record<string, Object>>();
    const rawPosts: Object[] = asArray(root['posts']);
    for (let i = 0; i < rawPosts.length; i++) {
      const pObj: Record<string, Object> | null = asRecord(rawPosts[i]);
      const tid: number = readPositiveNum(pObj, 'topic_id', 0);
      if (pObj !== null && tid > 0) {
        if (!firstPostsByTopicId.has(tid) || readNum(pObj, 'post_number', 0) === 1) {
          firstPostsByTopicId.set(tid, pObj);
        }
      }
    }
    const orderedIds: number[] = [];
    const seenIds: Set<number> = new Set<number>();
    firstPostsByTopicId.forEach((_v: Record<string, Object>, tid: number) => {
      if (!seenIds.has(tid)) {
        seenIds.add(tid);
        orderedIds.push(tid);
      }
    });
    topicsMap.forEach((_v: Record<string, Object>, tid: number) => {
      if (!seenIds.has(tid)) {
        seenIds.add(tid);
        orderedIds.push(tid);
      }
    });
    for (let i = 0; i < orderedIds.length; i++) {
      const tid: number = orderedIds[i];
      const tObj: Record<string, Object> | null = topicsMap.get(tid) ?? null;
      const pObj: Record<string, Object> | null = firstPostsByTopicId.get(tid) ?? null;
      const fallbackTitle: string = '话题 #' + tid.toString();
      const rawTitle: string = readNonEmptyStr(
        tObj,
        'title',
        readNonEmptyStr(tObj, 'fancy_title', readNonEmptyStr(pObj, 'topic_title_headline', fallbackTitle))
      );
      const cleanTitle: string = stripHtmlToPlainText(rawTitle).trim();
      const t: TopicSummary = new TopicSummary();
      t.id = tid;
      t.title = cleanTitle.length > 0 ? cleanTitle : fallbackTitle;
      t.slug = readStr(tObj, 'slug', '');
      t.categoryId = readNum(tObj, 'category_id', 4);
      const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(t.categoryId);
      if (cachedCat !== undefined) {
        t.categoryName = cachedCat.name;
        t.categoryColorHex = cachedCat.colorHex;
      }
      t.postsCount = Math.max(1, readNum(tObj, 'posts_count', 1));
      t.highestPostNumber = Math.max(t.postsCount, readNum(tObj, 'highest_post_number', t.postsCount));
      t.replyCount = Math.max(0, t.postsCount - 1, readNum(tObj, 'reply_count', 0));
      t.views = readNum(tObj, 'views', 0);
      t.likeCount = Math.max(readNum(tObj, 'like_count', 0), readNum(pObj, 'like_count', 0));
      t.tags = DiscourseClient.parseTagNames(tObj !== null ? tObj['tags'] : null);
      t.excerpt = stripHtmlToPlainText(readNonEmptyStr(pObj, 'blurb', readStr(tObj, 'excerpt', ''))).trim();
      t.pinned = false;
      t.closed = readBool(tObj, 'closed', false);
      t.archived = readBool(tObj, 'archived', false);
      t.unseen = readBool(tObj, 'unseen', false);
      t.unreadPosts = Math.max(0, readNum(tObj, 'unread_posts', 0));
      t.hasAcceptedAnswer = readBool(tObj, 'has_accepted_answer', false);
      t.createdAtIso = readNonEmptyStr(tObj, 'created_at', readStr(pObj, 'created_at', ''));
      t.lastPostedAtIso = readNonEmptyStr(tObj, 'last_posted_at', readNonEmptyStr(tObj, 'bumped_at', t.createdAtIso));
      const opUsername: string = readNonEmptyStr(pObj, 'username', readNonEmptyStr(tObj, 'last_poster_username', 'linuxdo')).trim();
      const opAvatarTpl: string = readNonEmptyStr(pObj, 'avatar_template', usersByName.get(opUsername.toLowerCase())?.avatarTemplate ?? '');
      const cachedOp: TopicUser | undefined = usersByName.get(opUsername.toLowerCase());
      const op: TopicUser = new TopicUser();
      op.id = cachedOp !== undefined && cachedOp.id > 0 ? cachedOp.id : readNum(pObj, 'user_id', 0);
      op.username = opUsername;
      op.name = readNonEmptyStr(pObj, 'name', cachedOp !== undefined ? cachedOp.name : opUsername);
      op.avatarTemplate = cachedOp !== undefined && cachedOp.avatarTemplate.length > 0 ? cachedOp.avatarTemplate : opAvatarTpl;
      op.animatedAvatar = cachedOp !== undefined ? cachedOp.animatedAvatar : '';
      if (op.avatarTemplate.length > 0) {
        DiscourseClient.cacheUserAvatar(op.username, op.avatarTemplate);
      }
      t.originalPoster = op;
      out.topics.push(t);
    }
    const groupedRec: Record<string, Object> | null = asRecord(root['grouped_search_result']);
    out.hasMore = readBool(groupedRec, 'more_full_page_results', false);
    return out;
  }

  private static parseFollowPostsToTopics(
    rawPosts: Object[],
    filterCategoryId: number,
    filterTag: string
  ): TopicSummary[] {
    const out: TopicSummary[] = [];
    const seenTopicIds: Set<number> = new Set<number>();
    const lowerTag: string = filterTag.trim().toLowerCase();
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec === null) {
        continue;
      }
      const topicRec: Record<string, Object> | null = asRecord(rec['topic']);
      const userRec: Record<string, Object> | null = asRecord(rec['user']);
      const tid: number = readNum(rec, 'topic_id', readNum(topicRec, 'id', 0));
      if (tid <= 0 || seenTopicIds.has(tid)) {
        continue;
      }
      const t: TopicSummary = new TopicSummary();
      t.id = tid;
      t.title = DiscourseClient.resolveCleanTopicTitle(topicRec !== null ? topicRec : rec);
      t.slug = readStr(topicRec, 'slug', '');
      t.categoryId = readNum(topicRec, 'category_id', readNum(rec, 'category_id', 0));
      const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(t.categoryId);
      if (cachedCat !== undefined) {
        t.categoryName = cachedCat.name;
        t.categoryColorHex = cachedCat.colorHex;
      }
      t.postsCount = Math.max(1, readNum(topicRec, 'posts_count', readNum(rec, 'post_number', 1)));
      t.highestPostNumber = Math.max(readNum(topicRec, 'highest_post_number', t.postsCount), t.postsCount);
      t.replyCount = Math.max(0, t.postsCount - 1);
      t.views = readNum(topicRec, 'views', 0);
      t.likeCount = readNum(topicRec, 'like_count', 0);
      t.excerpt = stripHtmlToPlainText(readStr(rec, 'excerpt', readStr(rec, 'cooked', '')));
      t.createdAtIso = readStr(rec, 'created_at', '');
      t.lastPostedAtIso = readStr(topicRec, 'last_posted_at', t.createdAtIso);
      t.closed = readBool(topicRec, 'closed', false);
      t.archived = readBool(topicRec, 'archived', false);
      t.pinned = readBool(topicRec, 'pinned', false) || readBool(topicRec, 'pinned_globally', false);
      t.hasAcceptedAnswer = readBool(topicRec, 'has_accepted_answer', false);

      t.tags = DiscourseClient.parseTagNames(topicRec !== null ? topicRec['tags'] : null);
      const op: TopicUser = new TopicUser();
      op.id = readNum(userRec, 'id', readNum(rec, 'user_id', 0));
      op.username = readStr(userRec, 'username', readStr(rec, 'username', ''));
      op.name = readStr(userRec, 'name', op.username);
      op.avatarTemplate = readStr(userRec, 'avatar_template', readStr(rec, 'avatar_template', ''));
      op.animatedAvatar = readStr(userRec, 'animated_avatar', readStr(rec, 'animated_avatar', ''));
      op.primaryGroupName = readStr(userRec, 'primary_group_name', '');
      op.flairUrl = readStr(userRec, 'flair_url', '');
      t.originalPoster = op;

      const catOk: boolean = filterCategoryId <= 0 || t.categoryId === filterCategoryId ||
        (cachedCat !== undefined && cachedCat.parentCategoryId === filterCategoryId);
      let tagOk: boolean = lowerTag.length === 0;
      if (!tagOk) {
        for (let j = 0; j < t.tags.length; j++) {
          if (t.tags[j].toLowerCase() === lowerTag) {
            tagOk = true;
            break;
          }
        }
      }
      if (catOk && tagOk) {
        seenTopicIds.add(tid);
        out.push(t);
      }
    }
    return out;
  }

  static async fetchPrivateMessages(
    username: string,
    box: PrivateMessageBoxKey,
    page: number
  ): Promise<ApiResult<FeedPageResult>> {
    let suffix: string = '';
    if (box === 'sent') {
      suffix = '-sent';
    } else if (box === 'archive') {
      suffix = '-archive';
    }
    let url: string = DiscourseClient.BASE_URL + '/topics/private-messages' + suffix + '/' + encodeURIComponent(username) + '.json';
    if (page > 0) {
      url += '?page=' + page.toString();
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    return DiscourseClient.parseTopicListResponse(resp, page, true, username);
  }

  private static isUnauthenticated403(resp: BridgeHttpResponse): boolean {
    if (resp.status === 401) {
      return true;
    }
    if (resp.status !== 403) {
      return false;
    }
    if (!ArkWebApiBridge.shared().hasAuthCookie()) {
      return true;
    }
    return resp.loggedOutHeader.toLowerCase() === 'true' || resp.body.includes('not_logged_in');
  }

  private static isWriteSessionLost(resp: BridgeHttpResponse): boolean {
    if (resp.isCloudflareChallenge()) {
      return false;
    }
    return resp.status === 401 ||
      resp.loggedOutHeader.toLowerCase() === 'true' ||
      DiscourseClient.isUnauthenticated403(resp);
  }

  private static writeFailureResult<T>(resp: BridgeHttpResponse, fallbackMessage: string = ''): ApiResult<T> {
    if (DiscourseClient.isWriteSessionLost(resp)) {
      return new ApiResult<T>(false, null, resp.status > 0 ? resp.status : 401, '登录状态已失效，请重新登录', false, true);
    }
    const msg: string = fallbackMessage.length > 0 ? fallbackMessage : DiscourseClient.extractErrorMessage(resp);
    return new ApiResult<T>(false, null, resp.status, msg, false, false);
  }

  private static parseTopicListResponse(
    resp: BridgeHttpResponse,
    page: number,
    privateMessages: boolean = false,
    viewerUsername: string = ''
  ): ApiResult<FeedPageResult> {
    if (resp.isPausedChallengeRead) {
      return new ApiResult<FeedPageResult>(false, null, resp.status, '站点正在限流检查，请稍后重试或去验证', true, false);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<FeedPageResult>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      const needsLogin: boolean = DiscourseClient.isUnauthenticated403(resp);
      return new ApiResult<FeedPageResult>(
        false,
        null,
        resp.status,
        needsLogin ? '该内容需要登录后查看' : DiscourseClient.extractErrorMessage(resp),
        false,
        needsLogin
      );
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<FeedPageResult>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }

    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<FeedPageResult>(false, null, resp.status, '响应格式异常，请稍后重试');
    }

    const usersMap: Map<number, TopicUser> = new Map<number, TopicUser>();
    const rawUsers: Object[] = asArray(root['users']);
    for (let i = 0; i < rawUsers.length; i++) {
      const uRec: Record<string, Object> | null = asRecord(rawUsers[i]);
      if (uRec !== null) {
        const u: TopicUser = DiscourseClient.mapTopicUser(uRec);
        if (u.id > 0) {
          usersMap.set(u.id, u);
        }
      }
    }

    const topicListObj: Record<string, Object> | null = asRecord(root['topic_list']);
    const rawTopics: Object[] = asArray(topicListObj !== null ? topicListObj['topics'] : null);
    const hasMoreUrlKey: boolean = topicListObj !== null && topicListObj['more_topics_url'] !== undefined;
    const moreUrl: string = readStr(topicListObj, 'more_topics_url', '');
    const perPage: number = readNum(topicListObj, 'per_page', 0);
    const pageResult: FeedPageResult = new FeedPageResult();
    pageResult.nextPage = page + 1;

    for (let i = 0; i < rawTopics.length; i++) {
      const tRec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (tRec === null) {
        continue;
      }
      pageResult.topics.push(DiscourseClient.mapTopicSummary(tRec, usersMap, privateMessages, viewerUsername));
    }
    pageResult.hasMore = hasMoreUrlKey
      ? moreUrl.trim().length > 0
      : pageResult.topics.length >= (perPage > 0 ? perPage : 15);
    return new ApiResult<FeedPageResult>(true, pageResult, resp.status);
  }

  static async fetchTopicDetail(
    topicId: number,
    targetPostNumber: number = 0,
    onlyOpUsername: string = '',
    summaryFilter: boolean = false,
    trackVisit: boolean = true,
    isBackground: boolean = false
  ): Promise<ApiResult<TopicDetail>> {
    const reportVisit: boolean = trackVisit && !isBackground;
    let url: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString();
    if (targetPostNumber > 1) {
      url += '/' + targetPostNumber.toString();
    }
    url += '.json?track_visit=' + (reportVisit ? 'true' : 'false');
    if (onlyOpUsername.trim().length > 0) {
      url += '&username_filters=' + encodeURIComponent(onlyOpUsername.trim());
    }
    if (summaryFilter) {
      url += '&filter=summary';
    }

    let hdrs: Map<string, string> | undefined = undefined;
    if (reportVisit) {
      hdrs = new Map<string, string>();
      hdrs.set('Discourse-Track-View', '1');
      hdrs.set('Discourse-Track-View-Topic-Id', topicId.toString());
    }

    const requestGeneration = ArkWebApiBridge.shared().getSessionGen();
    let resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
    if (!isBackground && requestGeneration === ArkWebApiBridge.shared().getSessionGen() && resp.status === 404 && !resp.isCloudflareChallenge()) {
      // 仅在浏览器 `_t` 真正缺失并成功从 SessionStore 回填时重放 1 次，避免已删帖连续触发双 404（对齐 v1.1.64 `fe86726`）
      const healedMissingT: boolean = await ArkWebApiBridge.shared().tryHealMissingSessionCookie();
      if (healedMissingT && requestGeneration === ArkWebApiBridge.shared().getSessionGen()) {
        resp = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
      }
    }
    if (
      reportVisit &&
      (resp.status === 502 || resp.status === 503 || resp.status === 504) &&
      !resp.isCloudflareChallenge()
    ) {
      let fallbackUrl: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString();
      if (targetPostNumber > 1) {
        fallbackUrl += '/' + targetPostNumber.toString();
      }
      fallbackUrl += '.json';
      const fallbackParams: string[] = [];
      if (onlyOpUsername.trim().length > 0) {
        fallbackParams.push('username_filters=' + encodeURIComponent(onlyOpUsername.trim()));
      }
      if (summaryFilter) {
        fallbackParams.push('filter=summary');
      }
      if (fallbackParams.length > 0) {
        fallbackUrl += '?' + fallbackParams.join('&');
      }
      resp = await DiscourseClient.executeReadHttp(fallbackUrl, undefined, isBackground);
    }
    if (resp.isPausedChallengeRead) {
      return new ApiResult<TopicDetail>(false, null, resp.status, '站点正在限流检查，请稍后重试或去验证', true, false);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<TopicDetail>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      const needsLogin: boolean = DiscourseClient.isUnauthenticated403(resp);
      return new ApiResult<TopicDetail>(
        false,
        null,
        resp.status,
        needsLogin ? '该话题需要登录后查看' : DiscourseClient.extractErrorMessage(resp),
        false,
        needsLogin
      );
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<TopicDetail>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }

    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<TopicDetail>(false, null, resp.status, '帖子解析失败');
    }

    const detail: TopicDetail = new TopicDetail();
    detail.id = readNum(root, 'id', topicId);
    detail.title = DiscourseClient.resolveCleanTopicTitle(root);
    detail.slug = readStr(root, 'slug', '');
    detail.categoryId = readNum(root, 'category_id', 0);
    const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(detail.categoryId);
    detail.categoryName = cachedCat !== undefined ? cachedCat.name : '';
    detail.categoryColorHex = cachedCat !== undefined ? cachedCat.colorHex : '0088CC';
    detail.postsCount = readNum(root, 'posts_count', 0);
    detail.highestPostNumber = readNum(root, 'highest_post_number', detail.postsCount);
    detail.lastReadPostNumber = readNum(root, 'last_read_post_number', 0);
    detail.views = readNum(root, 'views', 0);
    detail.likeCount = readNum(root, 'like_count', 0);
    detail.closed = readBool(root, 'closed', false);
    detail.archived = readBool(root, 'archived', false);
    detail.hasSummary = readBool(root, 'has_summary', false);
    detail.bookmarked = readBool(root, 'bookmarked', false);
    detail.archetype = readStr(root, 'archetype', '');

    const detailsRec: Record<string, Object> | null = asRecord(root['details']);
    if (detailsRec !== null) {
      detail.notificationLevel = readNum(detailsRec, 'notification_level', 1);
      detail.canInviteTo = readBool(detailsRec, 'can_invite_to', false);
      detail.canRemoveAllowedUsers = readBool(detailsRec, 'can_remove_allowed_users', false);
      const members: Object[] = asArray(detailsRec['allowed_users']);
      for (let i = 0; i < members.length; i++) {
        const name: string = readStr(asRecord(members[i]), 'username', '').trim();
        if (name.length > 0 && !detail.allowedUsers.includes(name)) {
          detail.allowedUsers.push(name);
        }
      }
      detail.canEditTopic = readBool(detailsRec, 'can_edit', false);
      const createdByRec: Record<string, Object> | null = asRecord(detailsRec['created_by']);
      if (createdByRec !== null) {
        detail.opUsername = readStr(createdByRec, 'username', '');
      }
    }
    const acceptedRec: Record<string, Object> | null = asRecord(root['accepted_answer']);
    if (acceptedRec !== null) {
      detail.acceptedAnswerPostNumber = readNum(acceptedRec, 'post_number', 0);
    }
    detail.hasAcceptedAnswer = readBool(root, 'has_accepted_answer', false) || detail.acceptedAnswerPostNumber > 0;

    detail.tags = DiscourseClient.parseTagNames(root['tags']);

    const postStream: Record<string, Object> | null = asRecord(root['post_stream']);
    const streamArr: Object[] = asArray(postStream !== null ? postStream['stream'] : null);
    for (let i = 0; i < streamArr.length; i++) {
      const pid: number = Number(streamArr[i]);
      if (Number.isFinite(pid) && pid > 0) {
        detail.streamIds.push(pid);
      }
    }

    const authorBadgeMap: Map<number, GrantedBadgeItem[]> = DiscourseClient.readTopicAuthorBadges(root, postStream);
    const rawPosts: Object[] = asArray(postStream !== null ? postStream['posts'] : null);
    for (let i = 0; i < rawPosts.length; i++) {
      const pRec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (pRec !== null) {
        const mapped: PostItem = DiscourseClient.mapPostItem(pRec);
        if (mapped.userId > 0) {
          DiscourseClient.mergeAuthorBadges(mapped, authorBadgeMap.get(mapped.userId));
        }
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
    detail.topicMap = DiscourseClient.parseTopicMapFromTopicJson(root, detail.posts);

    let resolvedBookmarkId: number = 0;
    let resolvedBookmarkName: string = '';
    let resolvedBookmarkReminderAt: string = '';
    const opStreamPostId: number = detail.streamIds.length > 0 ? detail.streamIds[0] : 0;
    let opFloorPost: PostItem | null = null;
    for (let i = 0; i < detail.posts.length; i++) {
      if (detail.posts[i].postNumber === 1) {
        opFloorPost = detail.posts[i];
        break;
      }
    }
    const opPostId: number = opFloorPost !== null && opFloorPost.id > 0 ? opFloorPost.id : opStreamPostId;
    const rootBookmarks: Object[] = asArray(root['bookmarks']);
    for (let i = 0; i < rootBookmarks.length; i++) {
      const bmRec: Record<string, Object> | null = asRecord(rootBookmarks[i]);
      const bid: number = readPositiveNum(bmRec, 'id', 0);
      if (bid <= 0) {
        continue;
      }
      const bmType: string = readStr(bmRec, 'bookmarkable_type', '').trim();
      const bmTargetId: number = readPositiveNum(bmRec, 'bookmarkable_id', 0);
      const isTopicOrOpBm: boolean =
        bmType.toLowerCase() === 'topic' ||
        (opPostId > 0 && bmType.toLowerCase() === 'post' && bmTargetId === opPostId) ||
        (bmType.length === 0 && rootBookmarks.length === 1 && detail.bookmarked);
      if (isTopicOrOpBm) {
        resolvedBookmarkId = bid;
        resolvedBookmarkName = readStr(bmRec, 'name', '').trim();
        resolvedBookmarkReminderAt = readStr(bmRec, 'reminder_at', '').trim();
        break;
      }
    }
    if (resolvedBookmarkId <= 0 && opFloorPost !== null && opFloorPost.bookmarkId > 0) {
      resolvedBookmarkId = opFloorPost.bookmarkId;
    }
    if (resolvedBookmarkName.length === 0 && opFloorPost !== null && opFloorPost.bookmarkName.trim().length > 0) {
      resolvedBookmarkName = opFloorPost.bookmarkName.trim();
    }
    if (resolvedBookmarkReminderAt.length === 0 && opFloorPost !== null && opFloorPost.bookmarkReminderAtIso.trim().length > 0) {
      resolvedBookmarkReminderAt = opFloorPost.bookmarkReminderAtIso.trim();
    }
    if (resolvedBookmarkId <= 0 && detail.bookmarked) {
      for (let i = 0; i < rootBookmarks.length; i++) {
        const bmRec: Record<string, Object> | null = asRecord(rootBookmarks[i]);
        const bid: number = readPositiveNum(bmRec, 'id', 0);
        if (bid > 0) {
          resolvedBookmarkId = bid;
          if (resolvedBookmarkName.length === 0) {
            resolvedBookmarkName = readStr(bmRec, 'name', '').trim();
          }
          if (resolvedBookmarkReminderAt.length === 0) {
            resolvedBookmarkReminderAt = readStr(bmRec, 'reminder_at', '').trim();
          }
          break;
        }
      }
    }
    detail.bookmarkId = resolvedBookmarkId;
    detail.bookmarkName = resolvedBookmarkName;
    detail.bookmarkReminderAtIso = resolvedBookmarkReminderAt;
    if (detail.id > 0) {
      if (detail.bookmarked && resolvedBookmarkId > 0) {
        DiscourseClient.putTopicBookmarkId(detail.id, resolvedBookmarkId);
      } else if (!detail.bookmarked) {
        DiscourseClient.topicBookmarkIdCache.delete(detail.id);
      }
    }

    const suggestedUsers: Map<number, TopicUser> = new Map<number, TopicUser>();
    const collectTopicUsers = (rawUserList: Object[]): void => {
      for (let u = 0; u < rawUserList.length; u++) {
        const uRec: Record<string, Object> | null = asRecord(rawUserList[u]);
        if (uRec !== null) {
          const tu: TopicUser = DiscourseClient.mapTopicUser(uRec);
          if (tu.id > 0) {
            suggestedUsers.set(tu.id, tu);
          }
        }
      }
    };
    collectTopicUsers(asArray(root['users']));
    collectTopicUsers(asArray(root['suggested_users']));
    if (detailsRec !== null) {
      collectTopicUsers(asArray(detailsRec['participants']));
    }
    const primarySuggested: Object[] = asArray(root['suggested_topics']);
    const suggestedRaw: Object[] = primarySuggested.length > 0 ? primarySuggested : asArray(root['related_topics']);
    for (let i = 0; i < suggestedRaw.length && detail.suggestedTopics.length < 8; i++) {
      const sRec: Record<string, Object> | null = asRecord(suggestedRaw[i]);
      if (sRec !== null) {
        const sTopic: TopicSummary = DiscourseClient.mapTopicSummary(sRec, suggestedUsers);
        if (sTopic.id > 0 && sTopic.id !== detail.id) {
          detail.suggestedTopics.push(sTopic);
        }
      }
    }
    return new ApiResult<TopicDetail>(true, detail, resp.status);
  }

  private static parseTopicMapFromTopicJson(root: Record<string, Object>, fallbackPosts: PostItem[]): TopicMapInfo | null {
    const detailsObj: Record<string, Object> | null = asRecord(root['details']);
    let createdAtIso: string = readStr(root, 'created_at', '').trim();
    if (createdAtIso.length === 0) {
      for (let i = 0; i < fallbackPosts.length; i++) {
        if (fallbackPosts[i].postNumber === 1) {
          createdAtIso = fallbackPosts[i].createdAtIso.trim();
          break;
        }
      }
    }
    let lastPostedAtIso: string = readStr(root, 'last_posted_at', '').trim();
    if (lastPostedAtIso.length === 0 && fallbackPosts.length > 0) {
      lastPostedAtIso = fallbackPosts[fallbackPosts.length - 1].createdAtIso.trim();
    }
    const participants: TopicMapParticipant[] = [];
    const rawParticipants: Object[] = asArray(detailsObj !== null ? detailsObj['participants'] : null);
    for (let i = 0; i < rawParticipants.length; i++) {
      const pObj: Record<string, Object> | null = asRecord(rawParticipants[i]);
      const uname: string = readStr(pObj, 'username', '').trim();
      if (pObj === null || uname.length === 0) {
        continue;
      }
      const p: TopicMapParticipant = new TopicMapParticipant();
      p.userId = readNum(pObj, 'id', 0);
      p.username = uname;
      const dName: string = readStr(pObj, 'name', '').trim();
      p.displayName = dName.length > 0 ? dName : uname;
      p.avatarTemplate = readStr(pObj, 'avatar_template', '').trim();
      p.postCount = Math.max(1, readNum(pObj, 'post_count', 1));
      if (p.avatarTemplate.length > 0) {
        DiscourseClient.cacheUserAvatar(uname, p.avatarTemplate);
      }
      participants.push(p);
    }
    const links: TopicMapLink[] = [];
    const rawLinks: Object[] = asArray(detailsObj !== null ? detailsObj['links'] : null);
    for (let i = 0; i < rawLinks.length; i++) {
      const lObj: Record<string, Object> | null = asRecord(rawLinks[i]);
      if (lObj === null || readBool(lObj, 'reflection', false)) {
        continue;
      }
      const rawUrl: string = readStr(lObj, 'url', '').trim();
      if (rawUrl.length === 0) {
        continue;
      }
      const link: TopicMapLink = new TopicMapLink();
      link.url = rawUrl;
      link.title = stripHtmlToPlainText(readStr(lObj, 'title', '')).trim();
      link.clicks = Math.max(0, readNum(lObj, 'clicks', 0));
      link.isInternal = readBool(lObj, 'internal', false) ||
        rawUrl.startsWith('/') ||
        rawUrl.toLowerCase().startsWith('https://linux.do');
      link.isAttachment = readBool(lObj, 'attachment', false);
      let domain: string = readNonEmptyStr(lObj, 'domain', readStr(lObj, 'root_domain', '')).trim();
      if (domain.length === 0) {
        const resolvedUrl: string = rawUrl.startsWith('/') ? ('https://linux.do' + rawUrl) : rawUrl;
        const m: RegExpExecArray | null = /^https?:\/\/([^/?#:]+)/i.exec(resolvedUrl);
        if (m !== null && (m[1] ?? '').length > 0) {
          domain = (m[1] ?? '').toLowerCase().replace(/^www\./, '');
        }
      }
      link.domain = domain;
      links.push(link);
    }
    links.sort((a: TopicMapLink, b: TopicMapLink): number => b.clicks - a.clicks);
    const participantCount: number = Math.max(readNum(root, 'participant_count', 0), participants.length);
    if (detailsObj === null && createdAtIso.length === 0 && lastPostedAtIso.length === 0 && participantCount === 0) {
      return null;
    }
    const info: TopicMapInfo = new TopicMapInfo();
    info.createdAtIso = createdAtIso;
    info.lastPostedAtIso = lastPostedAtIso;
    info.participantCount = participantCount;
    info.participants = participants;
    info.links = links;
    return info;
  }

  static async fetchTopicPostsByIds(topicId: number, postIds: number[]): Promise<ApiResult<PostItem[]>> {
    if (postIds.length === 0) {
      return new ApiResult<PostItem[]>(true, [], 200);
    }
    const qs: string[] = [];
    const batch: number[] = postIds.slice(0, 20);
    for (let i = 0; i < batch.length; i++) {
      qs.push('post_ids[]=' + encodeURIComponent(batch[i].toString()));
    }
    const url: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString() + '/posts.json?' + qs.join('&');
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isPausedChallengeRead) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '站点正在限流检查，请稍后重试或去验证', true, false);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const postStream: Record<string, Object> | null = asRecord(root['post_stream']);
    const authorBadgeMap: Map<number, GrantedBadgeItem[]> = root !== null
      ? DiscourseClient.readTopicAuthorBadges(root, postStream)
      : new Map<number, GrantedBadgeItem[]>();
    const rawPosts: Object[] = asArray(postStream !== null ? postStream['posts'] : null);
    const list: PostItem[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec !== null) {
        const mapped: PostItem = DiscourseClient.mapPostItem(rec);
        if (mapped.userId > 0) {
          DiscourseClient.mergeAuthorBadges(mapped, authorBadgeMap.get(mapped.userId));
        }
        list.push(mapped);
      }
    }
    return new ApiResult<PostItem[]>(true, list, resp.status);
  }

  /**
   * 轻量增量拉取话题尾部新回复（对齐 Android `fetchNewTopicReplies`：`/t/{id}/posts.json?post_number={after}&asc=true`）。
   */
  static async fetchNewTopicReplies(
    topicId: number,
    afterPostNumber: number,
    isBackground: boolean = true
  ): Promise<ApiResult<PostItem[]>> {
    if (topicId <= 0 || afterPostNumber < 0) {
      return new ApiResult<PostItem[]>(true, [], 200);
    }
    const anchorFloor: number = Math.max(1, Math.floor(afterPostNumber));
    const url: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString() +
      '/posts.json?post_number=' + anchorFloor.toString() + '&asc=true';
    const hdrs: Map<string, string> | undefined = isBackground
      ? new Map<string, string>([['Discourse-Background', 'true']])
      : undefined;
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      const needsLogin: boolean = DiscourseClient.isUnauthenticated403(resp);
      return new ApiResult<PostItem[]>(
        false,
        null,
        resp.status,
        needsLogin ? '该话题需要登录后查看' : DiscourseClient.extractErrorMessage(resp),
        false,
        needsLogin
      );
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const postStream: Record<string, Object> | null = asRecord(root['post_stream']);
    const authorBadgeMap: Map<number, GrantedBadgeItem[]> = DiscourseClient.readTopicAuthorBadges(root, postStream);
    const rawPosts: Object[] = asArray(postStream !== null ? postStream['posts'] : null);
    const newer: PostItem[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec !== null) {
        const mapped: PostItem = DiscourseClient.mapPostItem(rec);
        if (mapped.postNumber > afterPostNumber) {
          if (mapped.userId > 0) {
            DiscourseClient.mergeAuthorBadges(mapped, authorBadgeMap.get(mapped.userId));
          }
          newer.push(mapped);
        }
      }
    }
    newer.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);
    return new ApiResult<PostItem[]>(true, newer, resp.status);
  }

  static async fetchPostByNumber(topicId: number, postNumber: number): Promise<ApiResult<PostItem>> {
    const cached: PostItem | null = DiscourseClient.getCachedSinglePostByNumber(topicId, postNumber);
    if (cached !== null) {
      return new ApiResult<PostItem>(true, cached, 200);
    }
    const url: string = DiscourseClient.BASE_URL + '/posts/by_number/' + topicId.toString() + '/' + postNumber.toString() + '.json';
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<PostItem>(false, null, resp.status, '楼层不存在');
    }
    const mapped: PostItem = DiscourseClient.mapPostItem(root);
    DiscourseClient.putSinglePostCache(topicId, mapped);
    return new ApiResult<PostItem>(true, mapped, resp.status);
  }

  /**
   * `LD-023` 平铺线性流向上原地展开父楼补查 & `LD-025` 主帖导出补查：
   * 优先命中 `singlePostByFloorCache`，未命中时携带 `Discourse-Background: true`，429/挑战静默返回 `null`。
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
    const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const byNumUrl: string = DiscourseClient.BASE_URL + '/posts/by_number/' + topicId.toString() + '/' + postNumber.toString() + '.json';
    const byNumResp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(byNumUrl, bgHeaders, true);
    if (byNumResp.status >= 200 && byNumResp.status < 300 && !byNumResp.isCloudflareChallenge()) {
      const obj: Record<string, Object> | null = DiscourseClient.parseJsonObject(byNumResp.body);
      if (obj !== null) {
        const parsed: PostItem = DiscourseClient.mapPostItem(obj);
        if (parsed.topicId <= 0) {
          parsed.topicId = topicId;
        }
        DiscourseClient.putSinglePostCache(topicId, parsed);
        return parsed;
      }
    }
    if (byNumResp.status === 429 || byNumResp.isCloudflareChallenge() || byNumResp.isPausedChallengeRead) {
      return null;
    }
    const streamCandidateId: number = (postNumber - 1 >= 0 && postNumber - 1 < streamIds.length)
      ? streamIds[postNumber - 1]
      : 0;
    if (streamCandidateId <= 0) {
      return null;
    }
    const byIdUrl: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString() + '/posts.json?post_ids[]=' + encodeURIComponent(streamCandidateId.toString());
    const byIdResp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(byIdUrl, bgHeaders, true);
    if (byIdResp.status < 200 || byIdResp.status >= 300 || byIdResp.isCloudflareChallenge()) {
      return null;
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(byIdResp.body);
    const postStream: Record<string, Object> | null = asRecord(root !== null ? root['post_stream'] : null);
    const arr: Object[] = asArray(postStream !== null ? postStream['posts'] : null);
    let matched: PostItem | null = null;
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec !== null) {
        const p: PostItem = DiscourseClient.mapPostItem(rec);
        if (p.topicId <= 0) {
          p.topicId = topicId;
        }
        DiscourseClient.putSinglePostCache(topicId, p);
        if (p.postNumber === postNumber) {
          matched = p;
        } else if (matched === null) {
          matched = p;
        }
      }
    }
    return matched;
  }

  static async fetchPostReplies(postId: number, isBackground: boolean = false): Promise<ApiResult<PostItem[]>> {
    const url: string = DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '/replies.json';
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, isBackground);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '需要完成站点安全验证', !isBackground, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const trimmed: string = resp.body.trim();
    if (!trimmed.startsWith('[')) {
      return new ApiResult<PostItem[]>(true, [], resp.status);
    }
    try {
      const arr: Object[] = asArray(JSON.parse(trimmed) as Object);
      const list: PostItem[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec !== null) {
          list.push(DiscourseClient.mapPostItem(rec));
        }
      }
      return new ApiResult<PostItem[]>(true, list, resp.status);
    } catch (_err) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '子回复解析失败');
    }
  }

  private static confirmedPending(root: Record<string, Object>): boolean {
    const pending = asRecord(root['pending_post']);
    return readStr(root, 'action', '').toLowerCase() === 'enqueued' ||
      (pending !== null && readPositiveNum(pending, 'id', 0) > 0);
  }

  private static rejectedSubmission(root: Record<string, Object>): boolean {
    return root['success'] === false || root['ok'] === false || asArray(root['errors']).length > 0 ||
      readStr(root, 'error', '').length > 0;
  }

  private static unconfirmedSubmission<T>(status: number): ApiResult<T> {
    return new ApiResult<T>(false, null, status, '未能确认提交结果，草稿已保留。请先核对站内记录，避免重复发送');
  }

  private static isPreSendLocalAbort(resp: BridgeHttpResponse): boolean {
    if (resp.targetDispatched) {
      return false;
    }
    if (resp.status === 401 || resp.status === 403 || resp.status === 422 || resp.status === 429) {
      return false;
    }
    if (resp.body.startsWith('[BRIDGE_DIAG:bridge_engine_err]') ||
      resp.body.startsWith('[BRIDGE_DIAG:account_changed]')) {
      return false;
    }
    if (resp.responseSource === 'csrf' && (resp.status === 0 || resp.status === 408 || resp.status >= 500)) {
      return true;
    }
    return resp.body.startsWith('[BRIDGE_DIAG:pre_send_abort]') ||
      resp.body.startsWith('[BRIDGE_DIAG:origin_not_ready]') ||
      resp.body.startsWith('[BRIDGE_DIAG:webview_unavailable]') ||
      resp.body.startsWith('[BRIDGE_DIAG:csrf_') ||
      resp.body.startsWith('[BRIDGE_DIAG:signing_in]');
  }

  private static preSendAbortedSubmission<T>(resp: BridgeHttpResponse): ApiResult<T> {
    return new ApiResult<T>(false, null, resp.status, '网络连接或会话尚未就绪，本次内容尚未发出，请直接重试');
  }

  static async createReply(topicId: number, rawText: string, replyToPostNumber: number = 0): Promise<ApiResult<PostItem>> {
    const bodyParts: string[] = [
      'topic_id=' + encodeURIComponent(topicId.toString()),
      'raw=' + encodeURIComponent(rawText),
      'nested_post=true'
    ];
    if (replyToPostNumber > 0) {
      bodyParts.push('reply_to_post_number=' + encodeURIComponent(replyToPostNumber.toString()));
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts.json',
      'POST',
      undefined,
      bodyParts.join('&'),
      false,
      DiscourseClient.BASE_URL + '/t/' + topicId.toString()
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '发送前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      if (DiscourseClient.isPreSendLocalAbort(resp)) {
        return DiscourseClient.preSendAbortedSubmission<PostItem>(resp);
      }
      if (resp.status === 0 || resp.status === 408 || resp.status >= 500) {
        return DiscourseClient.unconfirmedSubmission<PostItem>(resp.status);
      }
      return DiscourseClient.writeFailureResult<PostItem>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || DiscourseClient.rejectedSubmission(root)) {
      return DiscourseClient.unconfirmedSubmission<PostItem>(resp.status);
    }
    if (DiscourseClient.confirmedPending(root)) {
      return new ApiResult<PostItem>(true, null, resp.status, '内容已提交审核，通过后将显示');
    }
    const postRec: Record<string, Object> | null = asRecord(root['post']) ?? root;
    if (readPositiveNum(postRec, 'id', 0) <= 0 || readPositiveNum(postRec, 'post_number', 0) <= 0 ||
      readNum(postRec, 'topic_id', topicId) !== topicId) {
      return DiscourseClient.unconfirmedSubmission<PostItem>(resp.status);
    }
    const mapped: PostItem = DiscourseClient.mapPostItem(postRec);
    if (mapped.topicId <= 0) {
      mapped.topicId = topicId;
    }
    if (mapped.replyToPostNumber <= 0 && replyToPostNumber > 0) {
      mapped.replyToPostNumber = replyToPostNumber;
    }
    mapped.isRead = true;
    return new ApiResult<PostItem>(true, mapped, resp.status);
  }

  static async createTopic(
    title: string,
    rawText: string,
    categoryId: number,
    tags: string[]
  ): Promise<ApiResult<number>> {
    const bodyParts: string[] = [
      'title=' + encodeURIComponent(title.trim()),
      'raw=' + encodeURIComponent(rawText),
      'category=' + encodeURIComponent(categoryId.toString()),
      'nested_post=true'
    ];
    const cleanTags: string[] = DiscourseClient.normalizeTagList(tags);
    for (let i = 0; i < cleanTags.length; i++) {
      bodyParts.push('tags[' + i.toString() + ']=' + encodeURIComponent(cleanTags[i]));
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts.json',
      'POST',
      undefined,
      bodyParts.join('&'),
      false,
      DiscourseClient.BASE_URL + '/'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '发布前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      if (DiscourseClient.isPreSendLocalAbort(resp)) {
        return DiscourseClient.preSendAbortedSubmission<number>(resp);
      }
      if (resp.status === 0 || resp.status === 408 || resp.status >= 500) {
        return DiscourseClient.unconfirmedSubmission<number>(resp.status);
      }
      return DiscourseClient.writeFailureResult<number>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || DiscourseClient.rejectedSubmission(root)) {
      return DiscourseClient.unconfirmedSubmission<number>(resp.status);
    }
    if (DiscourseClient.confirmedPending(root)) {
      return new ApiResult<number>(true, 0, resp.status, '话题已提交审核，通过后将发布');
    }
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    const createdTopicId: number = readNum(postRec, 'topic_id', readNum(root, 'topic_id', 0));
    if (createdTopicId <= 0) {
      return DiscourseClient.unconfirmedSubmission<number>(resp.status);
    }
    return new ApiResult<number>(true, createdTopicId, resp.status);
  }

  static async changePmMember(topicId: number, username: string, remove: boolean): Promise<ApiResult<boolean>> {
    const name: string = username.trim().replace(/^@/, '');
    if (topicId <= 0 || name.length === 0) {
      return new ApiResult<boolean>(false, null, 0, '请输入有效用户名');
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/' + topicId.toString() + (remove ? '/remove-allowed-user.json' : '/invite.json'),
      remove ? 'PUT' : 'POST', undefined, (remove ? 'username=' : 'user=') + encodeURIComponent(name));
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true);
    }
    const result: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (resp.status >= 200 && resp.status < 300 && result !== null &&
      (result['success'] === true || result['success'] === 'OK' || result['ok'] === true)) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp, '成员变更未确认，请刷新私信核对');
  }

  static async createPrivateMessage(
    title: string,
    rawText: string,
    targetUsernames: string[]
  ): Promise<ApiResult<number>> {
    const bodyParts: string[] = [
      'title=' + encodeURIComponent(title.trim()),
      'raw=' + encodeURIComponent(rawText),
      'archetype=private_message',
      'target_recipients=' + encodeURIComponent(targetUsernames.join(',')),
      'nested_post=true'
    ];
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts.json',
      'POST',
      undefined,
      bodyParts.join('&'),
      false,
      DiscourseClient.BASE_URL + '/'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '发送前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      if (DiscourseClient.isPreSendLocalAbort(resp)) {
        return DiscourseClient.preSendAbortedSubmission<number>(resp);
      }
      if (resp.status === 0 || resp.status === 408 || resp.status >= 500) {
        return DiscourseClient.unconfirmedSubmission<number>(resp.status);
      }
      return DiscourseClient.writeFailureResult<number>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || DiscourseClient.rejectedSubmission(root)) {
      return DiscourseClient.unconfirmedSubmission<number>(resp.status);
    }
    if (DiscourseClient.confirmedPending(root)) {
      return new ApiResult<number>(true, 0, resp.status, '私信已提交审核，通过后将发送');
    }
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    const createdTopicId: number = readPositiveNum(postRec, 'topic_id', readPositiveNum(root, 'topic_id', 0));
    if (createdTopicId <= 0) {
      return DiscourseClient.unconfirmedSubmission<number>(resp.status);
    }
    return new ApiResult<number>(true, createdTopicId, resp.status);
  }

  static async fetchPostById(postId: number, fromSearch: boolean = false): Promise<ApiResult<PostItem>> {
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const key: string = gen.toString() + '|' + postId.toString();
    const cached: PostItem | undefined = fromSearch ? DiscourseClient.searchPostCache.get(key) : undefined;
    if (cached !== undefined) {
      return new ApiResult<PostItem>(true, cached, 200);
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '.json',
      fromSearch ? new Map<string, string>([['Discourse-Background', 'true']]) : undefined,
      fromSearch
    );
    if (gen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<PostItem>(false, null, 0, '账号已切换');
    }
    if (resp.isCloudflareChallenge() || resp.isPausedChallengeRead) {
      return new ApiResult<PostItem>(false, null, resp.status,
        fromSearch ? '暂时无法解析楼层，请稍后重试' : '需要完成站点安全验证', !fromSearch, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null) ?? root;
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, resp.status, '帖子不存在');
    }
    const item: PostItem = DiscourseClient.mapPostItem(postRec);
    if (fromSearch && item.topicId > 0) {
      DiscourseClient.searchPostCache.put(key, item, 30000);
    }
    return new ApiResult<PostItem>(true, item, resp.status);
  }

  static async fetchRawPostForEdit(
    postId: number,
    topicId: number = 0,
    postNumber: number = 0
  ): Promise<ApiResult<RawPostEditSnapshot>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<RawPostEditSnapshot>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null) ?? root;
      if (postRec !== null && typeof postRec['raw'] === 'string') {
        const snap: RawPostEditSnapshot = new RawPostEditSnapshot(
          postRec['raw'] as string,
          readPositiveNum(postRec, 'post_number', postNumber),
          readPositiveNum(postRec, 'topic_id', topicId)
        );
        return new ApiResult<RawPostEditSnapshot>(true, snap, resp.status);
      }
    }
    if (topicId > 0 && postNumber > 0) {
      const rawResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/raw/' + topicId.toString() + '/' + postNumber.toString(),
        'GET'
      );
      if (rawResp.isCloudflareChallenge()) {
        return new ApiResult<RawPostEditSnapshot>(false, null, rawResp.status, '需要完成站点安全验证', true, false);
      }
      if (rawResp.status >= 200 && rawResp.status < 300) {
        const bodySample: string = rawResp.body.trim().slice(0, 128).toLowerCase();
        if (!bodySample.startsWith('<!doctype html') && !bodySample.startsWith('<html')) {
          return new ApiResult<RawPostEditSnapshot>(true, new RawPostEditSnapshot(rawResp.body, postNumber, topicId), rawResp.status);
        }
      }
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<RawPostEditSnapshot>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    return new ApiResult<RawPostEditSnapshot>(false, null, resp.status, '无法读取原帖内容，请稍后重试');
  }

  static async fetchRawPost(postId: number, topicId: number = 0, postNumber: number = 0): Promise<ApiResult<string>> {
    const res: ApiResult<RawPostEditSnapshot> = await DiscourseClient.fetchRawPostForEdit(postId, topicId, postNumber);
    if (res.ok && res.data !== null) {
      return new ApiResult<string>(true, res.data.raw, res.status);
    }
    return new ApiResult<string>(false, null, res.status, res.errorMessage, res.challengeRequired, res.authRequired);
  }

  private static async executeDiscourseSpecFallback(spec: DiscourseHttpSpec): Promise<DiscourseHttpReply> {
    const headers: Map<string, string> = new Map<string, string>();
    const hKeys: string[] = Object.keys(spec.headers);
    for (let i = 0; i < hKeys.length; i++) {
      headers.set(hKeys[i], spec.headers[hKeys[i]] ?? '');
    }
    if (spec.isBackground && !headers.has('Discourse-Background')) {
      headers.set('Discourse-Background', 'true');
    }
    let bodyStr: string = '';
    if (spec.jsonBody !== null && spec.jsonBody.length > 0) {
      bodyStr = spec.jsonBody;
      if (!headers.has('Content-Type')) {
        headers.set('Content-Type', 'application/json; charset=UTF-8');
      }
    } else if (spec.formEntries.length > 0) {
      const parts: string[] = [];
      for (let i = 0; i < spec.formEntries.length; i++) {
        parts.push(encodeURIComponent(spec.formEntries[i].key) + '=' + encodeURIComponent(spec.formEntries[i].value));
      }
      bodyStr = parts.join('&');
      if (!headers.has('Content-Type')) {
        headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
      }
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      spec.url,
      spec.method,
      headers.size > 0 ? headers : undefined,
      bodyStr,
      spec.isBackground
    );
    const isChallenge: boolean = resp.isCloudflareChallenge() || resp.isPausedChallengeRead;
    const isUnauth: boolean = !isChallenge && (resp.status === 401 || (resp.status === 403 && resp.body.includes('not_logged_in')));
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
    };
  }

  private static callDiscourse(
    op: string,
    params: Record<string, Object> = {}
  ): Promise<DiscourseCallResult> {
    const isBgOp: boolean = params['background'] === true ||
      op === 'send_topic_timings' ||
      op === 'record_template_use' ||
      op === 'fetch_cloud_drafts';
    if (!isBgOp &&
      params['forceRetry'] === undefined &&
      ArkWebApiBridge.shared().consumeForceRetryFlag(false)) {
      const effectiveParams: Record<string, Object> = {};
      const keys: string[] = Object.keys(params);
      for (let i = 0; i < keys.length; i++) {
        effectiveParams[keys[i]] = params[keys[i]];
      }
      effectiveParams['forceRetry'] = true;
      return LindoDiscourseClient.call(op, effectiveParams, (spec: DiscourseHttpSpec) => DiscourseClient.executeDiscourseSpecFallback(spec));
    }
    return LindoDiscourseClient.call(op, params, (spec: DiscourseHttpSpec) => DiscourseClient.executeDiscourseSpecFallback(spec));
  }

  private static discourseFailureToApiResult<T>(res: DiscourseCallResult, fallbackMsg: string = '请求失败，请稍后重试'): ApiResult<T> {
    const msg: string = res.errorMessageZh.trim().length > 0 ? res.errorMessageZh.trim() : fallbackMsg;
    return new ApiResult<T>(false, null, res.status, msg, res.isChallenge, res.isUnauthenticated);
  }

  static async editTopicMeta(
    topicId: number,
    title: string,
    categoryId: number,
    tags: string[]
  ): Promise<ApiResult<boolean>> {
    const cleanTags: string[] = DiscourseClient.normalizeTagList(tags);
    const params: Record<string, Object> = {};
    params['topicId'] = topicId;
    params['title'] = title.trim();
    params['includeCategoryAndTags'] = categoryId > 0;
    if (categoryId > 0) {
      params['categoryId'] = categoryId;
      params['tags'] = cleanTags as Object;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('update_topic_metadata', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseClient.discourseFailureToApiResult<boolean>(res, '更新话题失败，请稍后重试');
  }

  static async editPost(postId: number, rawText: string, editReason: string): Promise<ApiResult<PostItem>> {
    const bodyParts: string[] = [
      'post[raw]=' + encodeURIComponent(rawText),
      'post[edit_reason]=' + encodeURIComponent(editReason)
    ];
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '.json',
      'PUT',
      undefined,
      bodyParts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '编辑前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return DiscourseClient.writeFailureResult<PostItem>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null) ?? root;
    if (postRec === null || readNum(postRec, 'id', 0) !== postId) {
      return new ApiResult<PostItem>(false, null, resp.status, '编辑结果未确认，请核对原帖');
    }
    return new ApiResult<PostItem>(true, DiscourseClient.mapPostItem(postRec), resp.status);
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
      return new ApiResult<number>(false, null, upRes.status, '已导出，未发送');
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
    const generation = ArkWebApiBridge.shared().getSessionGen();
    const url: string = currentlyLiked
      ? DiscourseClient.BASE_URL + '/post_actions/' + postId.toString() + '.json?post_action_type_id=2'
      : DiscourseClient.BASE_URL + '/post_actions.json';
    const method: string = currentlyLiked ? 'DELETE' : 'POST';
    const body: string = currentlyLiked
      ? ''
      : 'id=' + encodeURIComponent(postId.toString()) + '&post_action_type_id=2&flag_topic=false';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, method, undefined, body);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    return DiscourseClient.confirmReaction(resp, postId, 'heart', generation);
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
    const cleaned: string = reactionId.trim().replace(/^:/, '').replace(/:$/, '').trim();
    const cleanReaction: string = cleaned.length > 0 ? cleaned : 'heart';
    const url: string = DiscourseClient.BASE_URL + '/discourse-reactions/posts/' + postId.toString() +
      '/custom-reactions/' + encodeURIComponent(cleanReaction) + '/toggle.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'PUT', undefined, '');
    if (resp.status === 404 && resp.targetDispatched && resp.responseSource === 'target' &&
      !resp.isCloudflareChallenge() && !DiscourseClient.isWriteSessionLost(resp) && !resp.body.trim().startsWith('<') &&
      cleanReaction === 'heart' && gen === ArkWebApiBridge.shared().getSessionGen()) {
      return await DiscourseClient.togglePostLike(postId, currentlyReacted);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    return DiscourseClient.confirmReaction(resp, postId, cleanReaction, gen);
  }

  private static async confirmReaction(resp: BridgeHttpResponse, postId: number, reaction: string,
    generation: number, checking: boolean = false): Promise<ApiResult<boolean>> {
    const unknown = '未能确认表态结果，请刷新后核对';
    if (!resp.targetDispatched || resp.responseSource !== 'target' || DiscourseClient.isWriteSessionLost(resp) ||
      resp.status < 200 || resp.status >= 300 || resp.body.trim().startsWith('<')) {
      return DiscourseClient.writeFailureResult<boolean>(resp, unknown);
    }
    const root = DiscourseClient.parseJsonObject(resp.body);
    if (root !== null) {
      if (DiscourseClient.rejectedSubmission(root) || readStr(root, 'error_type', '').length > 0 ||
        ((checking || root['id'] !== undefined) && readNum(root, 'id', 0) !== postId)) {
        return DiscourseClient.writeFailureResult<boolean>(resp, unknown);
      }
      if (root['current_user_reaction'] === null) {
        return new ApiResult<boolean>(true, false, resp.status);
      }
      const current = readStr(asRecord(root['current_user_reaction']), 'id', '').trim();
      if (current === reaction) {
        return new ApiResult<boolean>(true, true, resp.status);
      }
      if (reaction === 'heart' && root['current_user_reaction'] === undefined) {
        for (const entry of asArray(root['actions_summary'])) {
          const action = asRecord(entry);
          if (action !== null && readNum(action, 'id', 0) === 2 && typeof action['acted'] === 'boolean') {
            return new ApiResult<boolean>(true, readBool(action, 'acted', false), resp.status);
          }
        }
      }
    }
    // An ambiguous toggle must never be replayed. Reconcile once via a silent GET.
    if (!checking && generation === ArkWebApiBridge.shared().getSessionGen() && ArkWebApiBridge.shared().hasAuthCookie()) {
      const check = await DiscourseClient.executeReadHttp(DiscourseClient.BASE_URL + '/posts/' + postId.toString() +
        '.json', new Map<string, string>([['Discourse-Background', 'true']]), true);
      return DiscourseClient.confirmReaction(check, postId, reaction, generation, true);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp, unknown);
  }

  static async toggleTopicBookmark(
    topicId: number,
    currentlyBookmarked: boolean,
    firstPostId: number = 0,
    existingBookmarkId: number = 0
  ): Promise<ApiResult<boolean>> {
    if (!currentlyBookmarked) {
      const targetId: number = firstPostId > 0 ? firstPostId : topicId;
      const targetType: string = firstPostId > 0 ? 'Post' : 'Topic';
      const body: string = 'bookmarkable_id=' + encodeURIComponent(targetId.toString()) +
        '&bookmarkable_type=' + targetType + '&auto_delete_preference=0';
      const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/bookmarks.json',
        'POST',
        undefined,
        body
      );
      if (resp.isCloudflareChallenge()) {
        return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
      }
      if (resp.status >= 200 && resp.status < 300) {
        const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
        const bmObj: Record<string, Object> | null = asRecord(root !== null ? root['bookmark'] : null);
        const createdId: number = readPositiveNum(root, 'id', readPositiveNum(bmObj, 'id', 0));
        if (createdId > 0) {
          DiscourseClient.putTopicBookmarkId(topicId, createdId);
        }
        return new ApiResult<boolean>(true, true, resp.status);
      }
      return DiscourseClient.writeFailureResult<boolean>(resp);
    }

    const targetBookmarkId: number = existingBookmarkId > 0
      ? existingBookmarkId
      : DiscourseClient.getCachedTopicBookmarkId(topicId);
    if (targetBookmarkId > 0) {
      const delResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/bookmarks/' + targetBookmarkId.toString() + '.json',
        'DELETE',
        undefined,
        ''
      );
      if (delResp.isCloudflareChallenge()) {
        return new ApiResult<boolean>(false, null, delResp.status, '需要完成站点安全验证', true, false);
      }
      if (delResp.status >= 200 && delResp.status < 300) {
        DiscourseClient.topicBookmarkIdCache.delete(topicId);
        return new ApiResult<boolean>(true, false, delResp.status);
      }
      if (delResp.status !== 404) {
        return DiscourseClient.writeFailureResult<boolean>(delResp);
      }
    }
    const fallbackResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/' + topicId.toString() + '/remove_bookmarks.json',
      'PUT',
      undefined,
      ''
    );
    if (fallbackResp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, fallbackResp.status, '需要完成站点安全验证', true, false);
    }
    if (fallbackResp.status >= 200 && fallbackResp.status < 300) {
      DiscourseClient.topicBookmarkIdCache.delete(topicId);
      return new ApiResult<boolean>(true, false, fallbackResp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(fallbackResp);
  }

  static async togglePostBookmark(postId: number, existingBookmarkId: number): Promise<ApiResult<number>> {
    if (existingBookmarkId > 0) {
      const delResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/bookmarks/' + existingBookmarkId.toString() + '.json',
        'DELETE'
      );
      if (delResp.isCloudflareChallenge()) {
        return new ApiResult<number>(false, null, delResp.status, '需要完成站点安全验证', true, false);
      }
      if (delResp.status >= 200 && delResp.status < 300) {
        DiscourseClient.removeTopicBookmarkIdByBookmarkId(existingBookmarkId);
        return new ApiResult<number>(true, 0, delResp.status);
      }
      return DiscourseClient.writeFailureResult<number>(delResp);
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/bookmarks.json',
      'POST',
      undefined,
      'bookmarkable_id=' + encodeURIComponent(postId.toString()) + '&bookmarkable_type=Post&auto_delete_preference=0'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const bmObj: Record<string, Object> | null = asRecord(root !== null ? root['bookmark'] : null);
      const bid: number = readPositiveNum(root, 'id', readPositiveNum(bmObj, 'id', 0));
      return new ApiResult<number>(true, bid, resp.status);
    }
    return DiscourseClient.writeFailureResult<number>(resp);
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
    const parts: string[] = [
      'post_id=' + encodeURIComponent(postId.toString()),
      'poll_name=' + encodeURIComponent(pollName)
    ];
    for (let i = 0; i < optionIds.length; i++) {
      parts.push('options[]=' + encodeURIComponent(optionIds[i]));
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/polls/vote.json',
      'PUT',
      undefined,
      parts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PollModel>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return DiscourseClient.writeFailureResult<PollModel>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const pollRec: Record<string, Object> | null = asRecord(root !== null ? root['poll'] : null);
    const hasVoteField: boolean = root !== null && root['vote'] !== undefined;
    const voteArr: Object[] = asArray(root !== null ? root['vote'] : null);
    const myVotes: string[] = [];
    for (let i = 0; i < voteArr.length; i++) {
      const v: Object = voteArr[i];
      if (typeof v === 'string' && v.trim().length > 0) {
        myVotes.push(v.trim());
      } else if (typeof v === 'number' && Number.isFinite(v)) {
        myVotes.push(v.toString());
      }
    }
    const resolvedVotes: string[] = hasVoteField ? myVotes : optionIds.slice();
    if (pollRec === null) {
      return new ApiResult<PollModel>(false, null, resp.status, '投票响应异常');
    }
    const model: PollModel = DiscourseClient.mapPoll(pollRec, resolvedVotes);
    return new ApiResult<PollModel>(true, model, resp.status);
  }

  static async removePollVote(postId: number, pollName: string): Promise<ApiResult<PollModel>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/polls/vote.json?post_id=' + encodeURIComponent(postId.toString()) + '&poll_name=' + encodeURIComponent(pollName),
      'DELETE',
      undefined,
      'post_id=' + encodeURIComponent(postId.toString()) + '&poll_name=' + encodeURIComponent(pollName)
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PollModel>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return DiscourseClient.writeFailureResult<PollModel>(resp);
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    let pollRec: Record<string, Object> | null = asRecord(root !== null ? root['poll'] : null);
    if (pollRec === null && root !== null && root['options'] !== undefined) {
      pollRec = root;
    }
    if (pollRec === null) {
      return new ApiResult<PollModel>(false, null, resp.status, '撤回投票响应异常');
    }
    return new ApiResult<PollModel>(true, DiscourseClient.mapPoll(pollRec, []), resp.status);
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
    const cleanPage: number = Math.max(1, page);
    const url: string = DiscourseClient.BASE_URL + '/polls/voters.json?post_id=' + encodeURIComponent(postId.toString()) +
      '&poll_name=' + encodeURIComponent(pollName.trim()) +
      '&option_id=' + encodeURIComponent(optionId.trim()) +
      '&page=' + cleanPage.toString();
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<ReactionUserEntry[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<ReactionUserEntry[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const votersRec: Record<string, Object> | null = asRecord(root !== null ? root['voters'] : null);
    const out: ReactionUserEntry[] = [];
    if (votersRec === null) {
      return new ApiResult<ReactionUserEntry[]>(true, out, resp.status);
    }
    let rawArr: Object[] = asArray(votersRec[optionId]);
    if (rawArr.length === 0) {
      const keys: string[] = Object.keys(votersRec);
      for (let i = 0; i < keys.length; i++) {
        const candidate: Object[] = asArray(votersRec[keys[i]]);
        if (candidate.length > 0) {
          rawArr = candidate;
          break;
        }
      }
    }
    for (let i = 0; i < rawArr.length; i++) {
      const uRec: Record<string, Object> | null = asRecord(rawArr[i]);
      const uname: string = readStr(uRec, 'username', '').trim();
      if (uname.length > 0) {
        const entry: ReactionUserEntry = new ReactionUserEntry();
        entry.username = uname;
        entry.name = readStr(uRec, 'name', '');
        entry.avatarTemplate = readStr(uRec, 'avatar_template', '');
        out.push(entry);
      }
    }
    return new ApiResult<ReactionUserEntry[]>(true, out, resp.status);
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
        transientError: false
      };
    }
    const now: number = Date.now();
    if (DiscourseClient.getCfBlockUntilMs() > now || ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive()) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: true,
        retryAfterMs: 0,
        transientError: false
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
    const parts: string[] = [
      'topic_id=' + encodeURIComponent(topicId.toString()),
      'topic_time=' + encodeURIComponent(Math.round(topicTimeMs).toString())
    ];
    let maxReportedFloor: number = 0;
    timings.forEach((ms: number, postNumber: number) => {
      if (postNumber <= 0 || ms <= 0 || !Number.isFinite(ms)) {
        return;
      }
      if (postNumber > maxReportedFloor && ms >= 1000) {
        maxReportedFloor = postNumber;
      }
      parts.push(
        encodeURIComponent('timings[' + postNumber.toString() + ']') + '=' +
          encodeURIComponent(Math.min(360000, Math.round(ms)).toString())
      );
    });
    if (parts.length <= 2) {
      return { ok: false, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false };
    }
    const allowDispatch = (): boolean => ArkWebApiBridge.shared().matchesAccount(owner, ownerGeneration) &&
      ArkWebApiBridge.shared().hasAuthCookie();
    if (!allowDispatch()) {
      return { ok: false, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false };
    }
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Discourse-Logged-In', 'true');
    hdrs.set('Discourse-Background', 'true');
    hdrs.set('X-SILENCE-LOGGER', 'true');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/topics/timings',
      'POST',
      hdrs,
      parts.join('&'),
      true,
      DiscourseClient.BASE_URL + '/t/' + topicId.toString(),
      { allowDispatch: allowDispatch }
    );
    if (resp.status === 429 || resp.isCloudflareChallenge()) {
      DiagnosticLogger.warn('NETWORK', 'Timings', 'Deferred POST /topics/timings status=' + resp.status.toString());
    }
    if (resp.isCloudflareChallenge()) {
      return {
        ok: false,
        rateLimited: false,
        challengeRequired: true,
        retryAfterMs: 0,
        transientError: false
      };
    }
    if (resp.status === 429) {
      const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(resp.retryAfter, resp.rateLimitReset, resp.body, Date.now());
      return {
        ok: false,
        rateLimited: true,
        challengeRequired: false,
        retryAfterMs: waitMs,
        transientError: false
      };
    }
    // A successful CSRF preflight, HTML sign-in page or a late reply from another owner is not a timings receipt.
    const confirmed: boolean = ownerGeneration === ArkWebApiBridge.shared().getSessionGen() &&
      resp.targetDispatched && resp.responseSource === 'target' &&
      resp.status >= 200 && resp.status < 300 && !DiscourseClient.isWriteSessionLost(resp) &&
      !resp.body.trim().startsWith('<') && !/"success"\s*:\s*false/.test(resp.body);
    const summary: string = 'POST /topics/timings status=' + resp.status.toString() +
      ' floors=' + (parts.length - 2).toString() + ' activeMs=' + Math.round(topicTimeMs).toString();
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
        transientError: false
      };
    }
    DiagnosticLogger.warn('NETWORK', 'Timings', 'Unconfirmed ' + summary);
    const isTransient: boolean = resp.status === 0 || resp.status === 408 || (resp.status >= 500 && resp.status <= 599) ||
      (resp.status >= 200 && resp.status < 300 && !resp.targetDispatched && resp.responseSource === 'csrf');
    return {
      ok: false,
      rateLimited: false,
      challengeRequired: false,
      retryAfterMs: 0,
      transientError: isTransient
    };
  }

  static async sendTopicTimings(topicId: number, topicTimeMs: number, floorTimings: Map<number, number>): Promise<void> {
    await DiscourseClient.sendTopicTimingsWithResult(topicId, topicTimeMs, floorTimings);
  }

  private static normalizeNotificationsLoadMoreUrl(raw: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoDiscourseClient.normalizeNotificationsLoadMoreUrl(raw);
    }
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return '';
    }
    let resolved: string = trimmed;
    if (resolved.startsWith('/')) {
      resolved = DiscourseClient.BASE_URL + resolved;
    } else if (!resolved.startsWith('https://')) {
      resolved = DiscourseClient.BASE_URL + '/' + resolved;
    }
    if (!resolved.startsWith(DiscourseClient.BASE_URL + '/notifications')) {
      return '';
    }
    const qIdx: number = resolved.indexOf('?');
    const pathPart: string = qIdx >= 0 ? resolved.slice(0, qIdx) : resolved;
    const queryPart: string = qIdx >= 0 ? resolved.slice(qIdx) : '';
    const jsonPath: string = pathPart.endsWith('.json') ? pathPart : (pathPart + '.json');
    return jsonPath + queryPart;
  }

  private static isValidNotifActorCandidate(name: string): boolean {
    const trimmed: string = name.trim();
    if (trimmed.length === 0 || trimmed === '系统') {
      return false;
    }
    return !DiscourseClient.CONSOLIDATED_NOTIF_ACTOR_RE.test(trimmed);
  }

  private static parseNotificationItems(root: Record<string, Object> | null): NotificationItem[] {
    const rawList: Object[] = asArray(root !== null ? root['notifications'] : null);
    // 第一遍：采集同页真实用户头像模板写入缓存（对齐 Android LinDoNetworkStack.kt:6233-6254）
    for (let i = 0; i < rawList.length; i++) {
      const nRec: Record<string, Object> | null = asRecord(rawList[i]);
      if (nRec === null) {
        continue;
      }
      const dataRec: Record<string, Object> | null = asRecord(nRec['data']);
      const tpl: string = readNonEmptyStr(
        nRec,
        'acting_user_avatar_template',
        readNonEmptyStr(
          dataRec,
          'acting_user_avatar_template',
          readNonEmptyStr(dataRec, 'original_user_avatar_template', '')
        )
      ).trim();
      if (tpl.length === 0) {
        continue;
      }
      const candidates: string[] = [
        readStr(dataRec, 'original_username', ''),
        readStr(dataRec, 'username', ''),
        readStr(dataRec, 'display_username', ''),
        readStr(nRec, 'acting_user_name', ''),
        DiscourseClient.extractUsernameFromAvatarTemplate(tpl)
      ];
      for (let j = 0; j < candidates.length; j++) {
        if (DiscourseClient.isValidNotifActorCandidate(candidates[j])) {
          DiscourseClient.cacheUserAvatar(candidates[j], tpl);
          break;
        }
      }
    }

    const items: NotificationItem[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const nRec: Record<string, Object> | null = asRecord(rawList[i]);
      if (nRec === null) {
        continue;
      }
      const id: number = readNum(nRec, 'id', 0);
      if (id <= 0) {
        continue;
      }
      const item: NotificationItem = new NotificationItem();
      item.id = id;
      item.notificationType = readNum(nRec, 'notification_type', 0);
      item.read = readBool(nRec, 'read', true);
      item.createdAtIso = readStr(nRec, 'created_at', '');
      item.topicId = readNum(nRec, 'topic_id', 0);
      item.postNumber = readNum(nRec, 'post_number', 1);
      item.slug = readStr(nRec, 'slug', '');
      const dataRec: Record<string, Object> | null = asRecord(nRec['data']);
      const rawActingTpl: string = readNonEmptyStr(
        nRec,
        'acting_user_avatar_template',
        readNonEmptyStr(
          dataRec,
          'acting_user_avatar_template',
          readNonEmptyStr(dataRec, 'original_user_avatar_template', '')
        )
      ).trim();

      const rawDisplayUsername: string = readStr(dataRec, 'display_username', '').trim();
      const consolidatedMatch: RegExpExecArray | null = rawDisplayUsername.length > 0
        ? DiscourseClient.CONSOLIDATED_NOTIF_ACTOR_RE.exec(rawDisplayUsername)
        : null;
      const parsedConsolidatedCount: number = consolidatedMatch !== null
        ? (parseInt(consolidatedMatch[1] ?? '0', 10) || 0)
        : 0;
      const supportsConsolidated: boolean = item.notificationType === 2 || item.notificationType === 5 ||
        item.notificationType === 9 || item.notificationType === 19 || item.notificationType === 25 ||
        item.notificationType === 39;
      const consolidatedCount: number = supportsConsolidated ? readNum(dataRec, 'consolidated_count', 0) : 0;
      const rawCount: number = consolidatedCount > 0
        ? consolidatedCount
        : readPositiveNum(dataRec, 'count', readPositiveNum(dataRec, 'inbox_count', parsedConsolidatedCount));
      item.count = rawCount > 0 ? rawCount : 1;

      item.badgeId = readNum(dataRec, 'badge_id', 0);
      item.badgeName = readStr(dataRec, 'badge_name', '').trim();
      item.chatChannelId = readPositiveNum(nRec, 'chat_channel_id', readPositiveNum(dataRec, 'chat_channel_id', 0));
      item.chatMessageId = readPositiveNum(nRec, 'chat_message_id', readPositiveNum(dataRec, 'chat_message_id', 0));
      item.reactionIcon = readNonEmptyStr(
        dataRec,
        'reaction_icon',
        readNonEmptyStr(dataRec, 'reaction', readNonEmptyStr(dataRec, 'emoji', ''))
      ).trim();

      const actorCandidates: string[] = [
        consolidatedMatch === null ? rawDisplayUsername : '',
        readStr(dataRec, 'original_username', '').trim(),
        readStr(dataRec, 'username', '').trim(),
        readStr(dataRec, 'mentioned_by_username', '').trim(),
        DiscourseClient.extractUsernameFromAvatarTemplate(rawActingTpl),
        readStr(nRec, 'acting_user_name', '').trim()
      ];
      let primaryActor: string = '';
      for (let j = 0; j < actorCandidates.length; j++) {
        if (DiscourseClient.isValidNotifActorCandidate(actorCandidates[j])) {
          primaryActor = actorCandidates[j].trim();
          break;
        }
      }
      const secondActor: string = readStr(dataRec, 'username2', '').trim();
      if (
        primaryActor.length > 0 &&
        secondActor.length > 0 &&
        secondActor !== primaryActor &&
        DiscourseClient.isValidNotifActorCandidate(secondActor)
      ) {
        item.actorUsername = primaryActor + '、' + secondActor;
      } else {
        item.actorUsername = primaryActor;
      }

      const resolvedAvatarTpl: string = rawActingTpl.length > 0
        ? rawActingTpl
        : (primaryActor.length > 0 ? DiscourseClient.getCachedUserAvatar(primaryActor) : '');
      item.actingAvatarTemplate = resolvedAvatarTpl;
      if (primaryActor.length > 0 && resolvedAvatarTpl.length > 0) {
        DiscourseClient.cacheUserAvatar(primaryActor, resolvedAvatarTpl);
      }

      const cleanFancyTitle: string = stripHtmlToPlainText(readStr(nRec, 'fancy_title', '')).trim();
      const rawTopicTitle: string = readNonEmptyStr(
        dataRec,
        'topic_title',
        cleanFancyTitle.length > 0
          ? cleanFancyTitle
          : readNonEmptyStr(dataRec, 'title', readNonEmptyStr(dataRec, 'bookmark_name', ''))
      ).trim();
      const chatChannelTitle: string = readStr(dataRec, 'chat_channel_title', '').trim();
      const groupName: string = readStr(dataRec, 'group_name', '').trim();
      const customMessage: string = readStr(dataRec, 'message', '').trim();
      const isCustomI18nKey: boolean = customMessage.length > 0 && DiscourseClient.DOTTED_I18N_KEY_RE.test(customMessage);
      const translatedCustomMessage: string = DiscourseClient.translateNotificationCustomMessage(customMessage);
      const groupSummary: string = groupName.length > 0
        ? DiscourseClient.formatNotificationGroupSummary(item.notificationType, groupName, item.count)
        : '';
      const slugTitle: string = (item.slug.trim().length > 0 && item.slug.trim() !== 'topic')
        ? item.slug.trim().replace(/-/g, ' ')
        : '';

      item.groupName = groupName;
      item.customActionLabel = isCustomI18nKey ? translatedCustomMessage : '';

      if (rawTopicTitle.length > 0) {
        item.fancyTitle = stripHtmlToPlainText(rawTopicTitle);
      } else if (item.badgeName.length > 0) {
        item.fancyTitle = item.badgeName;
      } else if (chatChannelTitle.length > 0) {
        item.fancyTitle = chatChannelTitle;
      } else if (groupSummary.length > 0) {
        item.fancyTitle = groupSummary;
      } else if (translatedCustomMessage.length > 0) {
        item.fancyTitle = stripHtmlToPlainText(translatedCustomMessage);
      } else if (slugTitle.length > 0) {
        item.fancyTitle = slugTitle;
      } else if (item.topicId > 0) {
        item.fancyTitle = '话题 #' + item.topicId.toString();
      } else {
        item.fancyTitle = '';
      }

      const fallbackCustomExcerpt: string = isCustomI18nKey ? '' : translatedCustomMessage;
      const rawExcerpt: string = readNonEmptyStr(
        dataRec,
        'excerpt',
        readNonEmptyStr(
          nRec,
          'excerpt',
          readNonEmptyStr(
            dataRec,
            'chat_message',
            readNonEmptyStr(dataRec, 'original_post_excerpt', fallbackCustomExcerpt)
          )
        )
      ).trim();
      item.displayExcerpt = rawExcerpt.length > 0 ? stripHtmlToPlainText(rawExcerpt) : item.fancyTitle;
      items.push(item);
    }
    return items;
  }

  private static translateNotificationCustomMessage(raw: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoDiscourseClient.translateNotificationMessage(raw);
    }
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (!DiscourseClient.DOTTED_I18N_KEY_RE.test(trimmed)) {
      return trimmed;
    }
    const lower: string = trimmed.toLowerCase();
    if (lower.includes('solved') || lower.includes('accepted_notification')) {
      return '采纳了你的回答';
    }
    if (lower.includes('assign')) {
      return '指派了话题';
    }
    if (lower.includes('follow')) {
      return '关注了你';
    }
    if (lower.includes('bookmark')) {
      return '书签提醒';
    }
    return '';
  }

  private static formatNotificationGroupSummary(nType: number, groupName: string, count: number): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoDiscourseClient.formatNotificationGroupSummary(nType, groupName, count);
    }
    const g: string = groupName.trim();
    if (g.length === 0) {
      return '';
    }
    if (nType === 15) {
      return '群组 ' + g + ' 提及了你';
    }
    if (nType === 16) {
      return count > 0
        ? ('群组 ' + g + '（' + count.toString() + ' 条消息）')
        : ('群组 ' + g + ' 有新消息');
    }
    if (nType === 22) {
      return '已加入群组 ' + g;
    }
    if (nType === 23) {
      return count > 1
        ? (count.toString() + ' 条加入群组 ' + g + ' 的申请')
        : ('加入群组 ' + g + ' 的申请');
    }
    return count > 0
      ? ('群组 ' + g + '（' + count.toString() + ' 条消息）')
      : ('群组 ' + g);
  }

  static async fetchNotificationsPage(
    nextPageUrl: string = '',
    isBackground: boolean = false
  ): Promise<ApiResult<NotificationPageResult>> {
    const cleanNext: string = nextPageUrl.trim();
    const targetUrl: string = cleanNext.length > 0
      ? DiscourseClient.normalizeNotificationsLoadMoreUrl(cleanNext)
      : (DiscourseClient.BASE_URL + '/notifications.json?limit=60&silent=true');
    if (targetUrl.length === 0) {
      return new ApiResult<NotificationPageResult>(true, new NotificationPageResult(), 200);
    }
    const hdrs: Map<string, string> | undefined = isBackground
      ? new Map<string, string>([['Discourse-Background', 'true']])
      : undefined;
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(targetUrl, hdrs, isBackground);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<NotificationPageResult>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<NotificationPageResult>(false, null, resp.status, '登录后查看消息通知', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<NotificationPageResult>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<NotificationPageResult>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const pageOut: NotificationPageResult = new NotificationPageResult();
    pageOut.items = DiscourseClient.parseNotificationItems(root);
    const nextCursor: string = DiscourseClient.normalizeNotificationsLoadMoreUrl(
      readStr(root, 'load_more_notifications', '')
    );
    pageOut.nextPageUrl = (nextCursor.length > 0 && nextCursor !== targetUrl) ? nextCursor : '';
    return new ApiResult<NotificationPageResult>(true, pageOut, resp.status);
  }

  static async fetchNotifications(offset: number = 0): Promise<ApiResult<NotificationItem[]>> {
    let url: string = DiscourseClient.BASE_URL + '/notifications.json?limit=60&silent=true';
    if (offset > 0) {
      url += '&offset=' + offset.toString();
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<NotificationItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<NotificationItem[]>(false, null, resp.status, '登录后查看消息通知', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<NotificationItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<NotificationItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    return new ApiResult<NotificationItem[]>(true, DiscourseClient.parseNotificationItems(root), resp.status);
  }

  static async markNotificationRead(notificationId: number, isBackground: boolean = false): Promise<ApiResult<boolean>> {
    if (notificationId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效通知');
    }
    const hdrs: Map<string, string> | undefined = isBackground
      ? new Map<string, string>([['Discourse-Background', 'true']])
      : undefined;
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/notifications/mark-read.json',
      'PUT',
      hdrs,
      'id=' + encodeURIComponent(notificationId.toString()),
      isBackground
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp);
  }

  static async markAllNotificationsRead(): Promise<ApiResult<boolean>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/notifications/mark-read.json',
      'PUT',
      undefined,
      ''
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp);
  }


  static async searchTopics(query: string): Promise<ApiResult<TopicSummary[]>> {
    const trimmed: string = query.trim();
    if (trimmed.length === 0) {
      return new ApiResult<TopicSummary[]>(true, [], 200);
    }
    const url: string = DiscourseClient.BASE_URL + '/search.json?q=' + encodeURIComponent(trimmed);
    const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, bgHeaders, true);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<TopicSummary[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<TopicSummary[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<TopicSummary[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const rawTopics: Object[] = asArray(root['topics']);
    const items: TopicSummary[] = [];
    const emptyUsers: Map<number, TopicUser> = new Map<number, TopicUser>();
    for (let i = 0; i < rawTopics.length; i++) {
      const tRec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (tRec !== null) {
        items.push(DiscourseClient.mapTopicSummary(tRec, emptyUsers));
      }
    }
    return new ApiResult<TopicSummary[]>(true, items, resp.status);
  }

  static async searchFullSite(query: string, page: number = 1): Promise<ApiResult<GlobalSearchBundle>> {
    const trimmed: string = query.trim();
    if (trimmed.length === 0) {
      return new ApiResult<GlobalSearchBundle>(true, new GlobalSearchBundle(), 200);
    }
    let url: string = DiscourseClient.BASE_URL + '/search.json?q=' + encodeURIComponent(trimmed);
    if (page > 1) {
      url += '&page=' + page.toString();
    }
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const key: string = gen.toString() + '|' + url;
    const cached = DiscourseClient.fullSearchCache.get(key);
    if (cached) {
      return new ApiResult<GlobalSearchBundle>(true, cached, 200);
    }
    const inlineUserTerm: string = page === 1 ? DiscourseClient.extractInlineUserSearchTerm(trimmed) : '';
    const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const mainReq: Promise<BridgeHttpResponse> = DiscourseClient.executeReadHttp(url, bgHeaders, true);
    const dirUsersReq: Promise<TopicUser[]> = inlineUserTerm.length > 0
      ? DiscourseClient.searchDirectoryUsersSilent(inlineUserTerm, 6)
      : Promise.resolve([]);
    const resp: BridgeHttpResponse = await mainReq;
    const directoryUsers: TopicUser[] = await dirUsersReq;
    if (resp.isPausedChallengeRead) {
      return new ApiResult<GlobalSearchBundle>(false, null, resp.status, '搜索暂不可用，请稍后重试', false, false);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<GlobalSearchBundle>(false, null, resp.status, '搜索暂不可用，请稍后重试', false, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      const needsLogin: boolean = DiscourseClient.isUnauthenticated403(resp);
      const serverMsg: string = DiscourseClient.extractErrorMessage(resp);
      const deniedMsg: string = (serverMsg.length > 0 && !serverMsg.startsWith('请求失败'))
        ? serverMsg
        : '当前账号暂无权限查看此搜索结果';
      return new ApiResult<GlobalSearchBundle>(
        false,
        null,
        resp.status,
        needsLogin ? '登录后查看完整搜索结果' : deniedMsg,
        false,
        needsLogin
      );
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<GlobalSearchBundle>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<GlobalSearchBundle>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const bundle: GlobalSearchBundle = new GlobalSearchBundle();

    const topicMap: Map<number, TopicSummary> = new Map<number, TopicSummary>();
    const rawTopics: Object[] = asArray(root !== null ? root['topics'] : null);
    const emptyUsers: Map<number, TopicUser> = new Map<number, TopicUser>();
    for (let i = 0; i < rawTopics.length; i++) {
      const tRec: Record<string, Object> | null = asRecord(rawTopics[i]);
      if (tRec !== null) {
        const ts: TopicSummary = DiscourseClient.mapTopicSummary(tRec, emptyUsers);
        topicMap.set(ts.id, ts);
      }
    }

    const rawUsers: Object[] = asArray(root !== null ? root['users'] : null);
    const seenSearchUsers: Set<string> = new Set<string>();
    for (let i = 0; i < directoryUsers.length && bundle.users.length < 6; i++) {
      const u: TopicUser = directoryUsers[i];
      const key: string = u.username.trim().toLowerCase();
      if (key.length > 0 && !seenSearchUsers.has(key)) {
        seenSearchUsers.add(key);
        bundle.users.push(u);
      }
    }
    for (let i = 0; i < rawUsers.length; i++) {
      const uRec: Record<string, Object> | null = asRecord(rawUsers[i]);
      if (uRec !== null) {
        const u: TopicUser = DiscourseClient.mapTopicUser(uRec);
        const key: string = u.username.trim().toLowerCase();
        if (key.length > 0 && !seenSearchUsers.has(key)) {
          seenSearchUsers.add(key);
          bundle.users.push(u);
        }
      }
    }

    const rawTags: Object[] = asArray(root !== null ? root['tags'] : null);
    for (let i = 0; i < rawTags.length; i++) {
      const tVal: Object = rawTags[i];
      if (typeof tVal === 'string' && tVal.trim().length > 0) {
        const name: string = tVal.trim();
        bundle.tags.push(name);
        bundle.tagItems.push(new SearchTagItem(name, 0));
      } else {
        const tObj: Record<string, Object> | null = asRecord(tVal);
        const nm: string = readStr(tObj, 'name', '').trim();
        const cnt: number = readNum(tObj, 'topic_count', readNum(tObj, 'count', 0));
        if (nm.length > 0) {
          bundle.tags.push(nm);
          bundle.tagItems.push(new SearchTagItem(nm, cnt));
        }
      }
    }

    const rawPosts: Object[] = asArray(root !== null ? root['posts'] : null);
    for (let i = 0; i < rawPosts.length; i++) {
      const pRec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (pRec === null) {
        continue;
      }
      const hit: SearchHitItem = new SearchHitItem();
      hit.topicId = readNum(pRec, 'topic_id', 0);
      hit.postNumber = readNum(pRec, 'post_number', 1);
      hit.blurb = stripHtmlToPlainText(readStr(pRec, 'blurb', ''));
      hit.username = readStr(pRec, 'username', '');
      hit.avatarTemplate = readStr(pRec, 'avatar_template', '');
      hit.likeCount = readNum(pRec, 'like_count', 0);
      hit.createdAtIso = readStr(pRec, 'created_at', '');
      const tMeta: TopicSummary | undefined = topicMap.get(hit.topicId);
      if (tMeta !== undefined) {
        hit.title = tMeta.title;
        hit.categoryId = tMeta.categoryId;
        hit.postsCount = tMeta.postsCount;
        hit.visited = tMeta.lastReadPostNumber > 0;
      } else {
        hit.title = stripHtmlToPlainText(readNonEmptyStr(pRec, 'topic_title_headline', readNonEmptyStr(pRec, 'topic_title', ''))).trim();
      }
      if (hit.topicId > 0) {
        bundle.hits.push(hit);
      }
    }

    const seenHitTopics: Set<number> = new Set<number>();
    for (let i = 0; i < bundle.hits.length; i++) {
      seenHitTopics.add(bundle.hits[i].topicId);
    }
    if (rawTopics.length > 0) {
      topicMap.forEach((ts: TopicSummary) => {
        if (ts.id > 0 && !seenHitTopics.has(ts.id)) {
          seenHitTopics.add(ts.id);
          const hit: SearchHitItem = new SearchHitItem();
          hit.topicId = ts.id;
          hit.postNumber = 1;
          hit.postsCount = ts.postsCount;
          hit.title = ts.title;
          hit.blurb = ts.excerpt;
          hit.categoryId = ts.categoryId;
          hit.likeCount = ts.likeCount;
          hit.createdAtIso = ts.createdAtIso;
          hit.visited = ts.lastReadPostNumber > 0;
          bundle.hits.push(hit);
        }
      });
    }
    const groupedRec: Record<string, Object> | null = asRecord(root !== null ? root['grouped_search_result'] : null);
    bundle.hasMorePosts = readBool(groupedRec, 'more_full_page_results', false);
    if (gen === ArkWebApiBridge.shared().getSessionGen()) {
      DiscourseClient.fullSearchCache.put(key, bundle, 30000);
    }
    return new ApiResult<GlobalSearchBundle>(true, bundle, resp.status);
  }

  static async searchMentionUsers(term: string): Promise<TopicUser[]> {
    const bgHeaders: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/u/search/users.json?term=' + encodeURIComponent(term) + '&include_groups=true&include_mentionable_groups=true&limit=8',
      bgHeaders,
      true
    );
    if (resp.status < 200 || resp.status >= 300) {
      return [];
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const raw: Object[] = asArray(root !== null ? root['users'] : null);
    const out: TopicUser[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec !== null) {
        out.push(DiscourseClient.mapTopicUser(rec));
      }
    }
    return out;
  }

  // Only fetch site permissions when a typed tag has no match. Background failures
  // never prompt for verification, and never enable speculative tag creation.
  static async canCreateTag(): Promise<boolean> {
    const gen = ArkWebApiBridge.shared().getSessionGen();
    const key = gen.toString();
    const cached = DiscourseClient.tagPermissions.get(key);
    if (cached !== undefined) {
      return cached;
    }
    const headers: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const response = await DiscourseClient.executeReadHttp(DiscourseClient.BASE_URL + '/site.json', headers, true);
    if (gen !== ArkWebApiBridge.shared().getSessionGen()) {
      return false;
    }
    const site = response.status === 200 && !response.isCloudflareChallenge()
      ? DiscourseClient.parseJsonObject(response.body) : null;
    const allowed = readBool(site, 'can_create_tag', false);
    DiscourseClient.tagPermissions.put(key, allowed, site === null ? 60000 : 300000);
    return allowed;
  }

  static async searchTags(query: string, categoryId: number, selectedTags: string[] = [],
    browse: boolean = false): Promise<TagChoices | null> {
    const gen: number = ArkWebApiBridge.shared().getSessionGen();
    const term: string = query.trim().replace(/^#/, '').trim().toLowerCase();
    let url: string = DiscourseClient.BASE_URL + '/tags/filter/search.json?q=' + encodeURIComponent(term);
    if (!browse) {
      url += '&filterForInput=true&categoryId=' + categoryId.toString();
      for (const tag of selectedTags) {
        if (tag.trim().length > 0) {
          url += '&selected_tags%5B%5D=' + encodeURIComponent(tag.trim());
        }
      }
    }
    const key: string = gen.toString() + '|' + url;
    const cached = DiscourseClient.tagSearchCache.get(key);
    if (cached) {
      return cached;
    }
    const headers: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, headers, true);
    if (gen !== ArkWebApiBridge.shared().getSessionGen() || resp.status < 200 ||
      resp.status >= 300 || resp.isCloudflareChallenge()) {
      return null;
    }
    const root = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || !Array.isArray(root['results'])) {
      return null;
    }
    const choices = new TagChoices();
    const group = asRecord(root['required_tag_group']);
    choices.requiredGroup = group === null ? '' : readStr(group, 'name', '').trim();
    choices.forbiddenMessage = readStr(root, 'forbidden_message', '').trim();
    choices.maxTags = Math.max(0, readNum(root, 'max_tags_per_topic', 5));
    const seen: Set<string> = new Set<string>();
    for (const item of asArray(root['results'])) {
      const rec = asRecord(item);
      if (!rec) {
        continue;
      }
      const name: string = readNonEmptyStr(rec, 'name', readNonEmptyStr(rec, 'text', readNonEmptyStr(rec, 'id', ''))).trim();
      if (name.length === 0 || seen.has(name.toLowerCase())) {
        continue;
      }
      seen.add(name.toLowerCase());
      if (!browse && readBool(rec, 'disabled', false)) {
        choices.disabled.push(name);
        choices.disabledReasons.push(readNonEmptyStr(rec, 'title', '此分类不可选择该标签'));
      }
      if (browse) {
        choices.browseOptions.push(new SearchTagItem(name, Math.max(0, readNum(rec, 'count', readNum(rec, 'pm_count', 0)))));
      }
      choices.tags.push(name);
      if (choices.tags.length >= 100) {
        break;
      }
    }
    DiscourseClient.tagSearchCache.put(key, choices, browse ? 300000 : 30000);
    return choices;
  }

  static async fetchPublicUserCard(username: string, viewerUsername: string = ''): Promise<ApiResult<PublicUserCardModel>> {
    const encodedUser: string = encodeURIComponent(username);
    const userResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodedUser + '.json',
      'GET'
    );
    if (userResp.isCloudflareChallenge()) {
      return new ApiResult<PublicUserCardModel>(false, null, userResp.status, '需要完成站点安全验证', true, false);
    }
    if (userResp.status < 200 || userResp.status >= 300) {
      return new ApiResult<PublicUserCardModel>(false, null, userResp.status, DiscourseClient.extractErrorMessage(userResp));
    }
    const userRoot: Record<string, Object> | null = DiscourseClient.parseJsonObject(userResp.body);
    const uRec: Record<string, Object> | null = asRecord(userRoot !== null ? userRoot['user'] : null);
    if (uRec === null) {
      return new ApiResult<PublicUserCardModel>(false, null, userResp.status, '未找到用户资料');
    }

    const card: PublicUserCardModel = new PublicUserCardModel();
    card.id = readNum(uRec, 'id', 0);
    card.username = readStr(uRec, 'username', username);
    card.name = readStr(uRec, 'name', '');
    card.avatarTemplate = readStr(uRec, 'avatar_template', '');
    card.animatedAvatar = readStr(uRec, 'animated_avatar', '');
    card.flairUrl = readStr(uRec, 'flair_url', '');
    card.primaryGroupName = readStr(uRec, 'primary_group_name', '');
    card.trustLevel = readNum(uRec, 'trust_level', -1);
    card.canChatUser = readBool(uRec, 'can_chat_user', true);
    card.title = readStr(uRec, 'title', '');
    card.bioExcerpt = stripHtmlToPlainText(readNonEmptyStr(uRec, 'bio_excerpt', readNonEmptyStr(uRec, 'bio_raw', '')), true);
    card.location = readStr(uRec, 'location', '');
    card.website = readStr(uRec, 'website', '');
    card.websiteName = readStr(uRec, 'website_name', '');
    card.createdAtIso = readStr(uRec, 'created_at', '');
    card.lastSeenAtIso = readStr(uRec, 'last_seen_at', '');
    card.moderator = readBool(uRec, 'moderator', false);
    card.admin = readBool(uRec, 'admin', false);
    card.badgeCount = readNum(uRec, 'badge_count', 0);

    // Map featured badges（优先按 user.featured_user_badge_ids + root.user_badges 顺序映射，未命中再回落 root.badges）
    const badgeDefs: Map<number, GrantedBadgeItem> = new Map<number, GrantedBadgeItem>();
    const rawBadges: Object[] = asArray(userRoot !== null ? userRoot['badges'] : null);
    for (let i = 0; i < rawBadges.length; i++) {
      const bRec: Record<string, Object> | null = asRecord(rawBadges[i]);
      if (bRec === null) {
        continue;
      }
      const b: GrantedBadgeItem = new GrantedBadgeItem();
      b.id = readNum(bRec, 'id', 0);
      b.name = readStr(bRec, 'name', '');
      b.description = stripHtmlToPlainText(readStr(bRec, 'description', ''));
      b.badgeTypeId = readNum(bRec, 'badge_type_id', 3);
      b.grantCount = readNum(bRec, 'grant_count', 1);
      b.imageUrl = readStr(bRec, 'image_url', '');
      b.iconName = readStr(bRec, 'icon', '');
      b.granted = true;
      if (b.id > 0) {
        badgeDefs.set(b.id, b);
      }
    }
    const userBadgeByUbId: Map<number, number> = new Map<number, number>();
    const rawUserBadges: Object[] = asArray(userRoot !== null ? userRoot['user_badges'] : null);
    for (let i = 0; i < rawUserBadges.length; i++) {
      const ubRec: Record<string, Object> | null = asRecord(rawUserBadges[i]);
      const ubId: number = readNum(ubRec, 'id', 0);
      const bId: number = readNum(ubRec, 'badge_id', 0);
      if (ubId > 0 && bId > 0) {
        userBadgeByUbId.set(ubId, bId);
      }
    }
    const featuredIds: Object[] = asArray(uRec['featured_user_badge_ids']);
    const addedBadgeIds: Set<number> = new Set<number>();
    for (let i = 0; i < featuredIds.length && card.featuredBadges.length < 8; i++) {
      const ubId: number = Number(featuredIds[i]);
      if (!Number.isFinite(ubId) || ubId <= 0) {
        continue;
      }
      const bid: number = userBadgeByUbId.get(ubId) ?? 0;
      const def: GrantedBadgeItem | undefined = bid > 0 ? badgeDefs.get(bid) : undefined;
      if (def !== undefined && !addedBadgeIds.has(def.id)) {
        addedBadgeIds.add(def.id);
        card.featuredBadges.push(def);
      }
    }
    if (card.featuredBadges.length < 8) {
      badgeDefs.forEach((b: GrantedBadgeItem) => {
        if (card.featuredBadges.length < 8 && !addedBadgeIds.has(b.id)) {
          addedBadgeIds.add(b.id);
          card.featuredBadges.push(b);
        }
      });
    }

    // Fetch summary stats
    const sumResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodedUser + '/summary.json',
      'GET'
    );
    if (sumResp.status >= 200 && sumResp.status < 300) {
      const sumRoot: Record<string, Object> | null = DiscourseClient.parseJsonObject(sumResp.body);
      const usRec: Record<string, Object> | null = asRecord(sumRoot !== null ? sumRoot['user_summary'] : null);
      if (usRec !== null) {
        card.daysVisited = readNum(usRec, 'days_visited', 0);
        card.timeReadSecs = readNum(usRec, 'time_read', 0);
        card.topicsEntered = readNum(usRec, 'topics_entered', 0);
        card.postsReadCount = readNum(usRec, 'posts_read_count', 0);
        card.likesReceived = readNum(usRec, 'likes_received', 0);
        card.likesGiven = readNum(usRec, 'likes_given', 0);
        card.topicCount = readNum(usRec, 'topic_count', 0);
        card.postCount = readNum(usRec, 'post_count', 0);
        card.solvedCount = readNum(usRec, 'solved_count', 0);
      }
    }

    // Check following state
    if (viewerUsername.length > 0 && viewerUsername.toLowerCase() !== username.toLowerCase()) {
      const fResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(viewerUsername) + '/follow/following.json',
        'GET',
        undefined,
        '',
        true
      );
      if (fResp.status >= 200 && fResp.status < 300) {
        const arr: Object[] = DiscourseClient.extractFollowUserArray(fResp.body, 'following');
        for (let i = 0; i < arr.length; i++) {
          const fu: Record<string, Object> | null = asRecord(arr[i]);
          if (readStr(fu, 'username', '').toLowerCase() === username.toLowerCase()) {
            card.isFollowing = true;
            break;
          }
        }
      }
    }

    return new ApiResult<PublicUserCardModel>(true, card, userResp.status);
  }

  static async fetchUserSummaryStats(username: string): Promise<ApiResult<UserSummaryStats>> {
    const cleanUser: string = username.trim();
    if (cleanUser.length === 0) {
      return new ApiResult<UserSummaryStats>(false, null, 400, '缺少用户名');
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(cleanUser) + '/summary.json'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<UserSummaryStats>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<UserSummaryStats>(
        false,
        null,
        resp.status,
        DiscourseClient.extractErrorMessage(resp),
        false,
        resp.status === 401 || resp.status === 403
      );
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const usRec: Record<string, Object> | null = asRecord(root !== null ? root['user_summary'] : null);
    if (usRec === null) {
      return new ApiResult<UserSummaryStats>(false, null, resp.status, '无法解析成长统计数据');
    }
    const stats: UserSummaryStats = new UserSummaryStats();
    stats.daysVisited = readNum(usRec, 'days_visited', 0);
    stats.timeReadSecs = readNum(usRec, 'time_read', 0);
    stats.topicsEntered = readNum(usRec, 'topics_entered', 0);
    stats.postsReadCount = readNum(usRec, 'posts_read_count', 0);
    stats.likesReceived = readNum(usRec, 'likes_received', 0);
    stats.likesGiven = readNum(usRec, 'likes_given', 0);
    stats.topicCount = readNum(usRec, 'topic_count', 0);
    stats.postCount = readNum(usRec, 'post_count', 0);
    stats.solvedCount = readNum(usRec, 'solved_count', 0);
    return new ApiResult<UserSummaryStats>(true, stats, resp.status);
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
    let url: string = DiscourseClient.BASE_URL + '/user_actions.json?offset=' + offset.toString() +
      '&username=' + encodeURIComponent(username);
    if (filter.length > 0) {
      url += '&filter=' + encodeURIComponent(filter);
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<UserActivityRow[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<UserActivityRow[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<UserActivityRow[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const raw: Object[] = asArray(root['user_actions']);
    const items: UserActivityRow[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec === null) {
        continue;
      }
      const row: UserActivityRow = new UserActivityRow();
      row.topicId = readNum(rec, 'topic_id', 0);
      row.postNumber = readNum(rec, 'post_number', 1);
      row.title = stripHtmlToPlainText(readStr(rec, 'title', ''));
      row.excerpt = stripHtmlToPlainText(readStr(rec, 'excerpt', ''));
      row.categoryId = readNum(rec, 'category_id', 0);
      row.createdAtIso = readStr(rec, 'created_at', '');
      row.username = readNonEmptyStr(rec, 'acting_username', readNonEmptyStr(rec, 'username', username));
      row.avatarTemplate = readNonEmptyStr(rec, 'acting_avatar_template', readNonEmptyStr(rec, 'avatar_template', ''));
      row.actionType = readNum(rec, 'action_type', 0);
      if (row.topicId > 0) {
        items.push(row);
      }
    }
    return new ApiResult<UserActivityRow[]>(true, items, resp.status);
  }

  static async fetchUserBookmarks(username: string, page: number): Promise<ApiResult<BookmarkRowItem[]>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(username) + '/bookmarks.json?page=' + page.toString(),
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<BookmarkRowItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<BookmarkRowItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<BookmarkRowItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const listRec: Record<string, Object> | null = asRecord(root['user_bookmark_list']);
    const rawFromList: Object[] = asArray(listRec !== null ? listRec['bookmarks'] : null);
    const raw: Object[] = rawFromList.length > 0 ? rawFromList : asArray(root['bookmarks']);
    const items: BookmarkRowItem[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec === null) {
        continue;
      }
      const b: BookmarkRowItem = new BookmarkRowItem();
      b.id = readNum(rec, 'id', 0);
      b.bookmarkableId = readNum(rec, 'bookmarkable_id', 0);
      b.bookmarkableType = readStr(rec, 'bookmarkable_type', 'Topic');
      b.topicId = readPositiveNum(rec, 'topic_id', b.bookmarkableType === 'Topic' ? b.bookmarkableId : 0);
      b.postNumber = readPositiveNum(rec, 'linked_post_number', readPositiveNum(rec, 'post_number', 1));
      b.title = DiscourseClient.resolveCleanTopicTitle(rec);
      b.excerpt = stripHtmlToPlainText(readStr(rec, 'excerpt', ''));
      b.name = readStr(rec, 'name', '');
      b.reminderAtIso = readStr(rec, 'reminder_at', '');
      b.createdAtIso = readStr(rec, 'created_at', '');
      const uRec: Record<string, Object> | null = asRecord(rec['user']);
      b.username = readStr(uRec, 'username', '');
      b.avatarTemplate = readStr(uRec, 'avatar_template', '');
      items.push(b);
    }
    return new ApiResult<BookmarkRowItem[]>(true, items, resp.status);
  }

  static async fetchUserBadges(username: string, isBackground: boolean = false): Promise<ApiResult<GrantedBadgeItem[]>> {
    const cleanUser: string = username.trim();
    const isUserQuery: boolean = cleanUser.length > 0;
    const url: string = isUserQuery
      ? DiscourseClient.BASE_URL + '/user-badges/' + encodeURIComponent(cleanUser) + '.json?grouped=true'
      : DiscourseClient.BASE_URL + '/badges.json';
    const hdrs: Map<string, string> | undefined = isBackground
      ? new Map<string, string>([['Discourse-Background', 'true']])
      : undefined;
    const requestGeneration = ArkWebApiBridge.shared().getSessionGen();
    let resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
    if (!isBackground && requestGeneration === ArkWebApiBridge.shared().getSessionGen() && resp.status === 404 && !resp.isCloudflareChallenge()) {
      // 仅在浏览器 `_t` 真正缺失并成功从 SessionStore 回填时重放 1 次，避免已删帖连续触发双 404（对齐 v1.1.64 `fe86726`）
      const healedMissingT: boolean = await ArkWebApiBridge.shared().tryHealMissingSessionCookie();
      if (healedMissingT && requestGeneration === ArkWebApiBridge.shared().getSessionGen()) {
        resp = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
      }
    }
    if (isUserQuery && requestGeneration === ArkWebApiBridge.shared().getSessionGen() && !resp.isCloudflareChallenge() && (resp.status === 404 || resp.status === 400)) {
      resp = await DiscourseClient.executeReadHttp(
        DiscourseClient.BASE_URL + '/user_badges.json?username=' + encodeURIComponent(cleanUser) + '&grouped=true',
        hdrs,
        isBackground
      );
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<GrantedBadgeItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<GrantedBadgeItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<GrantedBadgeItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const groupingMap: Map<number, string> = new Map<number, string>();
    const rawGroupings: Object[] = asArray(root !== null ? root['badge_groupings'] : null);
    for (let i = 0; i < rawGroupings.length; i++) {
      const gRec: Record<string, Object> | null = asRecord(rawGroupings[i]);
      const gid: number = readNum(gRec, 'id', 0);
      const gName: string = readStr(gRec, 'name', '').trim();
      if (gid > 0 && gName.length > 0) {
        groupingMap.set(gid, gName);
      }
    }
    const rawBadges: Object[] = asArray(root !== null ? root['badges'] : null);
    const badgeMap: Map<number, GrantedBadgeItem> = new Map<number, GrantedBadgeItem>();
    for (let i = 0; i < rawBadges.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawBadges[i]);
      if (rec === null) {
        continue;
      }
      if (!isUserQuery && (!readBool(rec, 'enabled', true) || !readBool(rec, 'listable', true))) {
        continue;
      }
      const item: GrantedBadgeItem = new GrantedBadgeItem();
      item.id = readNum(rec, 'id', 0);
      item.name = readStr(rec, 'name', '');
      item.description = stripHtmlToPlainText(readStr(rec, 'description', ''));
      item.longDescription = stripHtmlToPlainText(readStr(rec, 'long_description', ''));
      item.badgeTypeId = readNum(rec, 'badge_type_id', 3);
      item.badgeGroupingId = readNum(rec, 'badge_grouping_id', 0);
      item.badgeGroupingName = groupingMap.get(item.badgeGroupingId) ?? '';
      item.grantCount = readNum(rec, 'grant_count', 1);
      item.imageUrl = readStr(rec, 'image_url', '');
      item.iconName = readStr(rec, 'icon', '');
      item.allowTitle = readBool(rec, 'allow_title', false);
      item.granted = false;
      if (item.id > 0) {
        badgeMap.set(item.id, item);
      }
    }
    const rawGrants: Object[] = asArray(root !== null ? root['user_badges'] : null);
    if (isUserQuery) {
      const out: GrantedBadgeItem[] = [];
      const seen: Set<number> = new Set<number>();
      for (let i = 0; i < rawGrants.length; i++) {
        const gre: Record<string, Object> | null = asRecord(rawGrants[i]);
        const bid: number = readNum(gre, 'badge_id', 0);
        const def: GrantedBadgeItem | undefined = badgeMap.get(bid);
        if (def !== undefined && !seen.has(bid)) {
          seen.add(bid);
          def.granted = true;
          def.userBadgeId = readNum(gre, 'id', 0);
          def.grantedAtIso = readStr(gre, 'granted_at', '');
          const cnt: number = readNum(gre, 'count', 0);
          if (cnt > 0) {
            def.grantCount = cnt;
          }
          out.push(def);
        }
      }
      return new ApiResult<GrantedBadgeItem[]>(true, out, resp.status);
    }
    const allList: GrantedBadgeItem[] = [];
    badgeMap.forEach((b: GrantedBadgeItem) => {
      allList.push(b);
    });
    return new ApiResult<GrantedBadgeItem[]>(true, allList, resp.status);
  }

  static async setUserBadgeTitle(username: string, userBadgeId: number): Promise<ApiResult<boolean>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(username) + '/preferences/badge_title.json',
      'PUT',
      undefined,
      'user_badge_id=' + encodeURIComponent(userBadgeId.toString())
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp);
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

  private static async fetchReadTopicsPage(page: number, generation: number,
    owner: string): Promise<ApiResult<FeedPageResult>> {
    let url: string = DiscourseClient.BASE_URL + '/read.json';
    if (page > 0) {
      url += '?page=' + page.toString();
    }
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (ArkWebApiBridge.shared().getSessionGen() !== generation) {
      return new ApiResult<FeedPageResult>(false, null, 0, '登录状态已变化');
    }
    const result = DiscourseClient.parseTopicListResponse(resp, page);
    if (page === 0 && result.ok && result.data !== null) {
      DiscourseClient.readHistoryPageZero.put(owner, result.data, 60000);
    }
    return result;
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

  static async fetchUserFollowFeed(username: string): Promise<ApiResult<FollowFeedRow[]>> {
    const encoded: string = encodeURIComponent(username);
    let resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/follow/posts/' + encoded + '.json?limit=30',
      'GET'
    );
    if (!resp.isCloudflareChallenge() && (resp.status === 404 || resp.status === 400)) {
      resp = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/u/' + encoded + '/follow/feed.json',
        'GET'
      );
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<FollowFeedRow[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<FollowFeedRow[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<FollowFeedRow[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const rawPosts: Object[] = asArray(root['posts']);
    const out: FollowFeedRow[] = [];
    for (let i = 0; i < rawPosts.length; i++) {
      const rec: Record<string, Object> | null = asRecord(rawPosts[i]);
      if (rec === null) {
        continue;
      }
      const row: FollowFeedRow = new FollowFeedRow();
      const topicRec: Record<string, Object> | null = asRecord(rec['topic']);
      const userRec: Record<string, Object> | null = asRecord(rec['user']);
      row.topicId = readPositiveNum(rec, 'topic_id', readPositiveNum(topicRec, 'id', 0));
      row.postNumber = readNum(rec, 'post_number', 1);
      row.title = DiscourseClient.resolveCleanTopicTitle(topicRec);
      row.excerpt = stripHtmlToPlainText(readNonEmptyStr(rec, 'excerpt', readNonEmptyStr(rec, 'cooked', '')));
      row.categoryId = readNum(topicRec, 'category_id', 0);
      row.createdAtIso = readStr(rec, 'created_at', '');
      row.username = readNonEmptyStr(userRec, 'username', readNonEmptyStr(rec, 'username', ''));
      row.displayName = readNonEmptyStr(userRec, 'name', row.username);
      row.avatarTemplate = readNonEmptyStr(userRec, 'avatar_template', readNonEmptyStr(rec, 'avatar_template', ''));
      if (row.topicId > 0) {
        out.push(row);
      }
    }
    return new ApiResult<FollowFeedRow[]>(true, out, resp.status);
  }

  private static extractFollowUserArray(body: string, kind: 'following' | 'followers'): Object[] {
    const trimmed: string = body.trim();
    if (trimmed.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(trimmed) as Object;
      if (Array.isArray(parsed)) {
        return parsed as Object[];
      }
      const obj: Record<string, Object> | null = asRecord(parsed);
      if (obj === null) {
        return [];
      }
      const primary: Object[] = asArray(obj[kind]);
      if (primary.length > 0) {
        return primary;
      }
      const usersArr: Object[] = asArray(obj['users']);
      if (usersArr.length > 0) {
        return usersArr;
      }
      return asArray(obj['follow']);
    } catch (_err) {
      return [];
    }
  }

  static async fetchUserFollowUsers(username: string, kind: 'following' | 'followers'): Promise<ApiResult<TopicUser[]>> {
    const endpoint: string = kind === 'following' ? 'following.json' : 'followers.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(username) + '/follow/' + endpoint,
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<TopicUser[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<TopicUser[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const trimmed: string = resp.body.trim();
    if (!trimmed.startsWith('[') && !trimmed.startsWith('{')) {
      return new ApiResult<TopicUser[]>(false, null, resp.status, '关注列表解析失败');
    }
    const arr: Object[] = DiscourseClient.extractFollowUserArray(trimmed, kind);
    const users: TopicUser[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec !== null) {
        users.push(DiscourseClient.mapTopicUser(rec));
      }
    }
    return new ApiResult<TopicUser[]>(true, users, resp.status);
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
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/discourse-boosts/posts/' + postId.toString() + '/boosts.json',
      'POST',
      headers,
      'raw=' + encodeURIComponent(trimmed)
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp);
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
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/api/direct-message-channels',
      'POST',
      headers,
      encodeURIComponent('target_usernames[]') + '=' + encodeURIComponent(clean)
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const channelObj: Record<string, Object> | null = asRecord(root !== null ? root['channel'] : null);
      const id: number = readPositiveNum(channelObj, 'id', 0);
      if (id > 0) {
        return new ApiResult<number>(true, id, resp.status);
      }
      return new ApiResult<number>(false, null, resp.status, '无法获取聊天频道编号');
    }
    return DiscourseClient.writeFailureResult<number>(resp, '无法向该用户发起聊天');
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
    const isUpdate: boolean = existingBookmarkId > 0;
    const resolvedType: string = bookmarkableType.trim().toLowerCase() === 'topic' ? 'Topic' : 'Post';
    const parts: string[] = [
      'bookmarkable_id=' + encodeURIComponent(bookmarkableId.toString()),
      'bookmarkable_type=' + encodeURIComponent(resolvedType),
      'auto_delete_preference=0'
    ];
    const cleanName: string = name.trim();
    if (cleanName.length > 0 || isUpdate) {
      parts.push('name=' + encodeURIComponent(cleanName));
    }
    const cleanReminder: string = reminderAtIso.trim();
    if (cleanReminder.length > 0 || isUpdate) {
      parts.push('reminder_at=' + encodeURIComponent(cleanReminder));
    }
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + (isUpdate ? '/bookmarks/' + existingBookmarkId.toString() + '.json' : '/bookmarks.json'),
      isUpdate ? 'PUT' : 'POST',
      headers,
      parts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const bmObj: Record<string, Object> | null = asRecord(root !== null ? root['bookmark'] : null);
      const id: number = readPositiveNum(root, 'id', readPositiveNum(bmObj, 'id', existingBookmarkId > 0 ? existingBookmarkId : 0));
      if (id > 0 && topicIdForCache > 0) {
        DiscourseClient.putTopicBookmarkId(topicIdForCache, id);
      }
      return new ApiResult<number>(true, id, resp.status);
    }
    return DiscourseClient.writeFailureResult<number>(resp);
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

  static async fetchCloudDrafts(): Promise<ApiResult<CloudDraftItem[]>> {
    const params: Record<string, Object> = {};
    if (ArkWebApiBridge.shared().consumeForceRetryFlag(false)) {
      params['forceRetry'] = true;
    }
    const res: DiscourseCallResult = await DiscourseClient.callDiscourse('fetch_cloud_drafts', params);
    if (!res.ok) {
      return DiscourseClient.discourseFailureToApiResult<CloudDraftItem[]>(res, '加载云端草稿失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    const arr: Object[] = asArray(root !== null ? root['drafts'] : null);
    const out: CloudDraftItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec === null) {
        continue;
      }
      const key: string = readStr(rec, 'draftKey', '').trim();
      if (key.length === 0) {
        continue;
      }
      const item: CloudDraftItem = new CloudDraftItem();
      item.draftKey = key;
      item.sequence = readNum(rec, 'sequence', 0);
      item.action = readNonEmptyStr(rec, 'action', 'reply');
      item.title = readStr(rec, 'title', '');
      item.raw = readStr(rec, 'raw', '');
      item.categoryId = readNum(rec, 'categoryId', 0);
      item.topicId = readNum(rec, 'topicId', 0);
      item.replyToPostNumber = readNum(rec, 'replyToPostNumber', 0);
      item.editPostId = readNum(rec, 'postId', 0);
      item.recipients = readStr(rec, 'recipients', '');
      item.createdAtIso = readStr(rec, 'createdAt', '');
      item.tags = DiscourseClient.parseTagNames(rec['tags']);
      if (item.raw.trim().length > 0 || item.title.trim().length > 0 || item.recipients.trim().length > 0) {
        out.push(item);
      }
    }
    return new ApiResult<CloudDraftItem[]>(true, out, res.status);
  }

  private static parseDraftData(key: string, sequence: number, dataObj: Record<string, Object> | null,
    rec: Record<string, Object>): CloudDraftItem {
    const item: CloudDraftItem = new CloudDraftItem();
    item.draftKey = key;
    item.sequence = sequence;
    const defaultAction: string = key === 'new_topic'
      ? 'createTopic'
      : (key.startsWith('new_private_message') ? 'privateMessage' : (key.startsWith('edit_post_') ? 'edit' : 'reply'));
    item.action = readNonEmptyStr(dataObj, 'action', defaultAction);
    item.title = readNonEmptyStr(dataObj, 'title', readNonEmptyStr(rec, 'title', ''));
    item.raw = readStr(dataObj, 'reply', '');
    item.categoryId = readPositiveNum(dataObj, 'categoryId', readPositiveNum(dataObj, 'category_id', readPositiveNum(rec, 'category_id', 0)));
    let parsedTopicId: number = readPositiveNum(dataObj, 'topicId', readPositiveNum(dataObj, 'topic_id', readPositiveNum(rec, 'topic_id', 0)));
    if (parsedTopicId <= 0 && key.startsWith('topic_')) {
      const tm: RegExpExecArray | null = /^topic_(\d+)/.exec(key);
      if (tm !== null) {
        parsedTopicId = Number(tm[1] ?? '0') || 0;
      }
    }
    item.topicId = parsedTopicId;
    item.replyToPostNumber = readPositiveNum(dataObj, 'replyToPostNumber', readPositiveNum(dataObj, 'postNumber', readPositiveNum(rec, 'post_number', 0)));
    let parsedEditPostId: number = readPositiveNum(dataObj, 'postId', readPositiveNum(dataObj, 'post_id', 0));
    if (parsedEditPostId <= 0 && key.startsWith('edit_post_')) {
      const em: RegExpExecArray | null = /^edit_post_(\d+)/.exec(key);
      if (em !== null) {
        parsedEditPostId = Number(em[1] ?? '0') || 0;
      }
    }
    item.editPostId = parsedEditPostId;
    item.recipients = DiscourseClient.parseDraftRecipients(dataObj);
    item.createdAtIso = readStr(rec, 'created_at', '');
    item.tags = DiscourseClient.parseTagNames(dataObj !== null ? dataObj['tags'] : null);
    return item;
  }

  static async fetchCloudDraft(key: string): Promise<ApiResult<DraftLookup>> {
    const headers: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/drafts/' + encodeURIComponent(key) + '.json', headers, true);
    const invalid: ApiResult<DraftLookup> = new ApiResult<DraftLookup>(false, null, resp.status, '云端草稿暂不可用');
    if (resp.status !== 200 || resp.isCloudflareChallenge()) {
      return invalid;
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const sequence: number = readNum(root, 'draft_sequence', readNum(root, 'sequence', -1));
    if (root === null || DiscourseClient.rejectedSubmission(root) || !Number.isInteger(sequence) || sequence < 0 || root['draft'] === undefined) {
      return invalid;
    }
    const lookup: DraftLookup = new DraftLookup();
    lookup.sequence = sequence;
    const draft: Object = root['draft'];
    if (draft !== null && draft !== '') {
      const data: Record<string, Object> | null = typeof draft === 'string'
        ? DiscourseClient.parseJsonObject(draft) : asRecord(draft);
      if (data === null || (data['reply'] === undefined && data['title'] === undefined && data['recipients'] === undefined)) {
        return invalid;
      }
      lookup.item = DiscourseClient.parseDraftData(key, sequence, data, root);
    }
    return new ApiResult<DraftLookup>(true, lookup, resp.status);
  }

  private static parseDraftRecipients(dataObj: Record<string, Object> | null): string {
    if (dataObj === null) {
      return '';
    }
    const keys: string[] = ['recipients', 'target_recipients', 'target_usernames'];
    for (let k = 0; k < keys.length; k++) {
      const val: Object | undefined = dataObj[keys[k]];
      if (typeof val === 'string' && val.trim().length > 0) {
        return val.trim();
      }
      const arr: Object[] = asArray(val);
      if (arr.length > 0) {
        const names: string[] = [];
        for (let i = 0; i < arr.length; i++) {
          const elem: Object = arr[i];
          if (typeof elem === 'string' && elem.trim().length > 0) {
            names.push(elem.trim());
          } else {
            const obj: Record<string, Object> | null = asRecord(elem);
            const nm: string = readNonEmptyStr(obj, 'username', readNonEmptyStr(obj, 'name', readNonEmptyStr(obj, 'id', ''))).trim();
            if (nm.length > 0) {
              names.push(nm);
            }
          }
        }
        if (names.length > 0) {
          return names.join(',');
        }
      }
    }
    return '';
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
    const dataPayload: Record<string, Object> = {
      'reply': raw,
      'action': action,
      'tags': tags
    };
    if (title.trim().length > 0) {
      dataPayload['title'] = title.trim();
    }
    if (categoryId > 0) {
      dataPayload['categoryId'] = categoryId;
    }
    if (topicId > 0) {
      dataPayload['topicId'] = topicId;
    }
    if (replyToPostNumber > 0) {
      dataPayload['replyToPostNumber'] = replyToPostNumber;
    }
    if (recipients.trim().length > 0) {
      dataPayload['recipients'] = recipients.trim();
    }
    const bodyParts: string[] = [
      'draft_key=' + encodeURIComponent(draftKey),
      'sequence=' + encodeURIComponent(sequence.toString()),
      'data=' + encodeURIComponent(JSON.stringify(dataPayload))
    ];
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Discourse-Background', 'true');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/drafts.json',
      'POST',
      hdrs,
      bodyParts.join('&'),
      true,
      topicId > 0 ? (DiscourseClient.BASE_URL + '/t/' + topicId.toString()) : (DiscourseClient.BASE_URL + '/')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const next: number = readNum(root, 'draft_sequence', -1);
      if (Number.isInteger(next) && next > sequence && root !== null && !DiscourseClient.rejectedSubmission(root) && root['conflict'] !== true) {
        return new ApiResult<number>(true, next, resp.status);
      }
      return new ApiResult<number>(false, null, 409, '云端版本已变化，请核对草稿');
    }
    return DiscourseClient.writeFailureResult<number>(resp);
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
      return DiscourseClient.discourseFailureToApiResult<boolean>(res, '删除云端草稿失败');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    if (!readBool(rec, 'deleted', false)) {
      return new ApiResult<boolean>(false, null, 409, '云端草稿仍存在，已保留最新版本，请重新确认');
    }
    return new ApiResult<boolean>(true, true, res.status);
  }

  static async updateUserProfileInfo(
    username: string,
    name: string,
    bioRaw: string,
    location: string,
    website: string,
    canEditBio: boolean = true
  ): Promise<ApiResult<boolean>> {
    const cleanUser: string = username.trim();
    if (cleanUser.length === 0) {
      return new ApiResult<boolean>(false, null, 400, '缺少用户名');
    }
    const parts: string[] = [
      'name=' + encodeURIComponent(name.trim()),
      'location=' + encodeURIComponent(location.trim()),
      'website=' + encodeURIComponent(website.trim())
    ];
    if (canEditBio) {
      parts.push('bio_raw=' + encodeURIComponent(bioRaw.trim()));
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(cleanUser) + '.json',
      'PUT',
      undefined,
      parts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return DiscourseClient.writeFailureResult<boolean>(resp);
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
      return new ApiResult<DirectChatSnapshot>(false, null, 429, '请求较频繁，请稍后再试');
    }
    const startGen: number = ArkWebApiBridge.shared().getSessionGen();
    const hdrs: Map<string, string> = new Map<string, string>();
    if (!interactive) {
      hdrs.set('Discourse-Background', 'true');
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/api/me/channels',
      'GET',
      hdrs,
      '',
      !interactive
    );
    if (startGen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<DirectChatSnapshot>(false, null, 401, '账号已切换', false, true);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<DirectChatSnapshot>(false, null, resp.status, '需要完成站点验证后重新加载', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<DirectChatSnapshot>(false, null, resp.status, '登录状态已失效，请重新登录', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<DirectChatSnapshot>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const snapshot: DirectChatSnapshot | null = DirectChatUnread.parseDirectChatSnapshot(root, userId);
    if (snapshot === null) {
      return new ApiResult<DirectChatSnapshot>(false, null, resp.status, '聊天会话数据格式异常');
    }
    for (let i = 0; i < snapshot.channels.length; i++) {
      if (snapshot.channels[i].peer.length > 0 && snapshot.channels[i].avatar.length > 0) {
        DiscourseClient.cacheUserAvatar(snapshot.channels[i].peer, snapshot.channels[i].avatar);
      }
    }
    if (username.trim().length > 0) {
      ChatRuntimeStore.applySnapshot(username, snapshot);
    }
    return new ApiResult<DirectChatSnapshot>(true, snapshot, resp.status);
  }

  /**
   * 拉取指定聊天频道历史消息（每页 30 条，按 ID 升序返回，1:1 对齐 Android `fetchChatHistory`）。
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
    let url: string = DiscourseClient.BASE_URL +
      '/chat/api/channels/' + channelId.toString() + '/messages?page_size=30&direction=past';
    if (beforeMessageId > 0) {
      url += '&target_message_id=' + encodeURIComponent(beforeMessageId.toString());
    }
    const hdrs: Map<string, string> = new Map<string, string>();
    if (background) {
      hdrs.set('Discourse-Background', 'true');
    }
    const chatReferer: string = DiscourseClient.BASE_URL + '/chat/c/-/' + channelId.toString();
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      url,
      'GET',
      hdrs,
      '',
      background,
      chatReferer
    );
    if (startGen !== ArkWebApiBridge.shared().getSessionGen()) {
      return new ApiResult<ChatMessage[]>(false, null, 401, '账号已切换', false, true);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<ChatMessage[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<ChatMessage[]>(false, null, resp.status, '无权访问该聊天会话或登录已失效', false, resp.status === 401);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<ChatMessage[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const messages: ChatMessage[] | null = parseChatMessages(root, channelId);
    if (messages === null) {
      return new ApiResult<ChatMessage[]>(false, null, resp.status, '无法解析聊天记录');
    }
    for (let i = 0; i < messages.length; i++) {
      if (messages[i].author.length > 0 && messages[i].avatar.length > 0) {
        DiscourseClient.cacheUserAvatar(messages[i].author, messages[i].avatar);
      }
    }
    return new ApiResult<ChatMessage[]>(true, messages, resp.status);
  }

  /**
   * 发送聊天消息（支持引用 `in_reply_to_id` 与附件 `upload_ids[]`，1:1 对齐 Android `sendChatMessage`）。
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
    const parts: string[] = [
      'message=' + encodeURIComponent(message)
    ];
    if (uploadId > 0) {
      parts.push(encodeURIComponent('upload_ids[]') + '=' + encodeURIComponent(uploadId.toString()));
    }
    if (inReplyToId > 0) {
      parts.push('in_reply_to_id=' + encodeURIComponent(inReplyToId.toString()));
    }
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const chatReferer: string = DiscourseClient.BASE_URL + '/chat/c/-/' + channelId.toString();
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/' + channelId.toString() + '.json',
      'POST',
      hdrs,
      parts.join('&'),
      false,
      chatReferer
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const messageId: number = readPositiveNum(root, 'message_id', 0);
      if (messageId > 0) {
        return new ApiResult<number>(true, messageId, resp.status);
      }
      return new ApiResult<number>(false, null, resp.status, '未确认发送结果，请先刷新核对');
    }
    return DiscourseClient.writeFailureResult<number>(resp, '发送聊天消息失败');
  }

  /**
   * 标记聊天频道已读至指定消息 ID（1:1 对齐 Android `markChatRead`）。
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
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    hdrs.set('Discourse-Background', 'true');
    const chatReferer: string = DiscourseClient.BASE_URL + '/chat/c/-/' + channelId.toString();
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/api/channels/' + channelId.toString() + '/read',
      'PUT',
      hdrs,
      'message_id=' + encodeURIComponent(messageId.toString()),
      true,
      chatReferer
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const okStr: string = readStr(root, 'success', '').trim().toUpperCase();
      if (okStr === 'OK' || okStr === 'TRUE' || readBool(root, 'success', false)) {
        return new ApiResult<boolean>(true, true, resp.status);
      }
      return new ApiResult<boolean>(false, null, resp.status, '未能确认已读状态');
    }
    return DiscourseClient.writeFailureResult<boolean>(resp, '未能标为已读');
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
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/discourse_templates',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<ForumChatTemplate[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<ForumChatTemplate[]>(false, null, resp.status, '请先登录后使用模板', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<ForumChatTemplate[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null || !Array.isArray(root['templates'])) {
      return new ApiResult<ForumChatTemplate[]>(false, null, resp.status, '模板数据格式异常');
    }
    const arr: Object[] = asArray(root['templates']);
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
    out.sort((a: ForumChatTemplate, b: ForumChatTemplate): number => {
      if (b.usages !== a.usages) {
        return b.usages - a.usages;
      }
      return a.title.localeCompare(b.title);
    });
    return new ApiResult<ForumChatTemplate[]>(true, out, resp.status);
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
      const hdrs: Map<string, string> = new Map<string, string>();
      hdrs.set('Discourse-Background', 'true');
      const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/emojis.json',
        'GET',
        hdrs,
        '',
        true,
        DiscourseClient.BASE_URL + '/',
        { singleAttempt: true }
      );
      if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
        DiscourseClient.siteEmojisRetryAfterMs = Date.now() + 60_000;
        return false;
      }
      try {
        const parsed: Object = JSON.parse(resp.body) as Object;
        const entries: ServerEmojiEntry[] = [];
        if (Array.isArray(parsed)) {
          const arr: Object[] = parsed as Object[];
          for (let i = 0; i < arr.length; i++) {
            const obj: Record<string, Object> | null = asRecord(arr[i]);
            const name: string = readStr(obj, 'name', '').trim();
            const url: string = readStr(obj, 'url', '').trim();
            const group: string = readStr(obj, 'group', 'default').trim() || 'default';
            if (name.length > 0 && url.length > 0) {
              entries.push(new ServerEmojiEntry(group, name, url));
            }
          }
        } else {
          const rec: Record<string, Object> | null = asRecord(parsed);
          if (rec !== null) {
            const keys: string[] = Object.keys(rec);
            for (let k = 0; k < keys.length; k++) {
              const label: string = keys[k];
              const items: Object[] = asArray(rec[label]);
              for (let i = 0; i < items.length; i++) {
                const obj: Record<string, Object> | null = asRecord(items[i]);
                const name: string = readStr(obj, 'name', '').trim();
                const url: string = readStr(obj, 'url', '').trim();
                const grp: string = readStr(obj, 'group', label).trim() || label;
                if (name.length > 0 && url.length > 0) {
                  entries.push(new ServerEmojiEntry(grp, name, url));
                }
              }
            }
          }
        }
        if (entries.length > 0) {
          LinuxDoEmojiCatalog.registerDynamicServerEmojis(entries);
          DiscourseClient.siteEmojisRetryAfterMs = 0;
          return true;
        }
      } catch (_) {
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
    const seg: string = revision > 0 ? revision.toString() : 'latest';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '/revisions/' + seg + '.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostRevisionModel>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostRevisionModel>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<PostRevisionModel>(false, null, resp.status, '编辑记录解析失败');
    }
    const rev: PostRevisionModel = new PostRevisionModel();
    rev.postId = postId;
    rev.currentRevision = readNum(root, 'current_revision', revision > 0 ? revision : 2);
    rev.previousRevision = readNum(root, 'previous_revision', 0);
    rev.nextRevision = readNum(root, 'next_revision', 0);
    rev.versionCount = readNum(root, 'version_count', rev.currentRevision);
    rev.username = readStr(root, 'username', '');
    rev.displayName = readStr(root, 'display_name', '');
    rev.avatarTemplate = readStr(root, 'avatar_template', '');
    rev.createdAtIso = readStr(root, 'created_at', '');
    rev.editReason = readStr(root, 'edit_reason', '');
    const bodyChanges: Record<string, Object> | null = asRecord(root['body_changes']);
    rev.bodyChangesHtml = readStr(
      bodyChanges,
      'inline',
      readStr(bodyChanges, 'side_by_side_markdown', readStr(bodyChanges, 'side_by_side', ''))
    );
    const titleChanges: Record<string, Object> | null = asRecord(root['title_changes']);
    rev.titleChangesHtml = readStr(titleChanges, 'inline', readStr(titleChanges, 'side_by_side', ''));
    return new ApiResult<PostRevisionModel>(true, rev, resp.status);
  }

  static async fetchReactionUsers(postId: number, reactionId: string = ''): Promise<ApiResult<ReactionUserGroup[]>> {
    const qs: string = reactionId.trim().length > 0 ? '?reaction_value=' + encodeURIComponent(reactionId.trim()) : '';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/discourse-reactions/posts/' + postId.toString() + '/reactions-users.json' + qs,
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<ReactionUserGroup[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<ReactionUserGroup[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const arr: Object[] = asArray(root !== null ? root['reaction_users'] : null);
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
          entry.avatarTemplate = readStr(uRec, 'avatar_template', '');
          grp.users.push(entry);
        }
      }
      if (grp.users.length > 0) {
        groups.push(grp);
      }
    }
    return new ApiResult<ReactionUserGroup[]>(true, groups, resp.status);
  }

  static async fetchAllCommunityBadges(): Promise<ApiResult<GrantedBadgeItem[]>> {
    return DiscourseClient.fetchUserBadges('');
  }

  private static randomHex(byteCount: number): string {
    const chars: string = '0123456789abcdef';
    try {
      const rand: cryptoFramework.Random = cryptoFramework.createRandom();
      const blob: cryptoFramework.DataBlob = rand.generateRandomSync(byteCount);
      const bytes: Uint8Array = blob.data;
      let hex: string = '';
      for (let i = 0; i < bytes.length; i++) {
        const b: number = bytes[i];
        hex += chars.charAt((b >>> 4) & 0x0f) + chars.charAt(b & 0x0f);
      }
      if (hex.length === byteCount * 2) {
        return hex;
      }
    } catch (_err) {
      // fall through only if hardware RNG unavailable
    }
    let out: string = '';
    for (let i = 0; i < byteCount * 2; i++) {
      out += chars.charAt(Math.floor(Math.random() * 16));
    }
    return out;
  }

  private static async decryptRsaBase64(b64: string, priKey: cryptoFramework.PriKey): Promise<string> {
    const cleaned: string = b64.replace(/\s+/g, '');
    const cipherBytes: Uint8Array = DiscourseClient.base64Helper.decodeSync(cleaned);
    const transforms: string[] = ['RSA2048|PKCS1', 'RSA|PKCS1'];
    for (let i = 0; i < transforms.length; i++) {
      try {
        const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher(transforms[i]);
        await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, priKey, null);
        const plainBlob: cryptoFramework.DataBlob = await cipher.doFinal({ data: cipherBytes });
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        return decoder.decodeToString(plainBlob.data);
      } catch (_err) {
        // try next transform
      }
    }
    return '';
  }

  private static extractQueryParam(urlStr: string, key: string): string {
    const qIdx: number = urlStr.indexOf('?');
    if (qIdx < 0) {
      return '';
    }
    const pairs: string[] = urlStr.slice(qIdx + 1).split('&');
    for (let i = 0; i < pairs.length; i++) {
      const eq: number = pairs[i].indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const k: string = decodeURIComponent(pairs[i].slice(0, eq).split('+').join(' '));
      if (k === key) {
        return decodeURIComponent(pairs[i].slice(eq + 1).split('+').join(' '));
      }
    }
    return '';
  }

  /**
   * 1:1 对齐 Android 生成跨设备扫码登录二维码载荷 (`POST /user-api-key.json`)
   */
  static async generateCrossDeviceQrUri(username: string): Promise<ApiResult<string>> {
    try {
      const gen: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('RSA2048');
      const kp: cryptoFramework.KeyPair = await gen.generateKeyPair();
      const publicPem: string = kp.pubKey.getEncodedPem('X509');
      const nonce: string = DiscourseClient.randomHex(16);
      const clientId: string = 'lindo_hm_qr_' + DiscourseClient.randomHex(8);
      const body: string = [
        'application_name=' + encodeURIComponent('Lindo QR Login'),
        'client_id=' + encodeURIComponent(clientId),
        'scopes=' + encodeURIComponent('one_time_password'),
        'public_key=' + encodeURIComponent(publicPem),
        'nonce=' + encodeURIComponent(nonce),
        'auth_redirect=' + encodeURIComponent('discourse://auth_redirect')
      ].join('&');
      const headers: Map<string, string> = new Map<string, string>();
      headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
      const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/user-api-key.json',
        'POST',
        headers,
        body
      );
      if (resp.isCloudflareChallenge()) {
        return new ApiResult<string>(false, null, resp.status, '生成前需要完成安全验证', true, false);
      }
      if (resp.status < 200 || resp.status >= 300) {
        return new ApiResult<string>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
      }
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      const redirectUrl: string = readStr(root, 'redirect_url', '').trim();
      if (redirectUrl.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '服务端未返回授权结果，请先确认登录状态');
      }
      const rawPayload: string = DiscourseClient.extractQueryParam(redirectUrl, 'payload');
      const rawOtp: string = DiscourseClient.extractQueryParam(redirectUrl, 'oneTimePassword').length > 0
        ? DiscourseClient.extractQueryParam(redirectUrl, 'oneTimePassword')
        : DiscourseClient.extractQueryParam(redirectUrl, 'one_time_password');
      if (rawPayload.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '授权响应缺少加密载荷');
      }
      const payloadJson: string = await DiscourseClient.decryptRsaBase64(rawPayload, kp.priKey);
      const payloadObj: Record<string, Object> | null = DiscourseClient.parseJsonObject(payloadJson);
      if (payloadObj === null) {
        return new ApiResult<string>(false, null, resp.status, '授权载荷解密失败');
      }
      if (readStr(payloadObj, 'nonce', '') !== nonce) {
        return new ApiResult<string>(false, null, resp.status, '授权校验随机数不匹配');
      }
      const apiKey: string = readStr(payloadObj, 'key', '').trim();
      let otp: string = '';
      if (rawOtp.length > 0) {
        otp = (await DiscourseClient.decryptRsaBase64(rawOtp, kp.priKey)).trim();
      } else {
        otp = readStr(payloadObj, 'one_time_password', '').trim();
      }
      if (apiKey.length === 0 || otp.length === 0) {
        return new ApiResult<string>(false, null, resp.status, '一次性登录令牌解密失败');
      }
      const cleanUser: string = username.trim() === 'linuxdo_user' ? '' : username.trim();
      const expiresAtMs: number = Date.now() + 5 * 60 * 1000;
      return new ApiResult<string>(true, QrLoginCodec.encodePayload(apiKey, otp, cleanUser, expiresAtMs), 200);
    } catch (_err) {
      return new ApiResult<string>(false, null, 0, '生成跨设备登录二维码失败');
    }
  }

  private static isOtpRejectedByServerBody(body: string): boolean {
    const lower: string = body.toLowerCase();
    return lower.includes('missing, invalid or expired token') ||
      lower.includes('incorrect_otp') ||
      lower.includes('invalid_token') ||
      lower.includes('token has expired') ||
      lower.includes('expired token') ||
      lower.includes('not_found') ||
      (lower.includes('id="login-form"') && lower.includes('login-account-name'));
  }

  /**
   * 兑换 Discourse `one_time_password` 登录令牌（复用于跨设备 QR v2 扫码登录与系统浏览器 OAuth `auth_redirect` 一键授权）。
   */
  static async exchangeUserApiKeyOtp(
    otp: string,
    apiKey: string = '',
    expectedUsername: string = ''
  ): Promise<ApiResult<CurrentUserProfile>> {
    const cleanOtp: string = otp.trim();
    if (cleanOtp.length === 0) {
      return new ApiResult<CurrentUserProfile>(false, null, 400, '登录口令为空或无效');
    }
    try {
      const result = await ArkWebApiBridge.shared().runOtpHandoff<ApiResult<CurrentUserProfile>>(
        (previous: string) => DiscourseClient.verifyOtp(cleanOtp, expectedUsername.trim().toLowerCase(), previous),
        (res: ApiResult<CurrentUserProfile>): string => res.ok && res.data !== null ? res.data.username : ''
      );
      if (result.ok && apiKey.trim().length > 0) {
        const headers = new Map<string, string>();
        headers.set('User-Api-Key', apiKey.trim());
        ArkWebApiBridge.shared().executeHttp(DiscourseClient.BASE_URL + '/user-api-key/revoke.json',
          'POST', headers, '', true);
      }
      return result;
    } catch (_err) {
      return new ApiResult<CurrentUserProfile>(false, null, 0, '登录交接未完成，请重试');
    }
  }

  private static async verifyOtp(cleanOtp: string, expectedUser: string,
    prevAuthCookie: string): Promise<ApiResult<CurrentUserProfile>> {
    const otpHeaders: Map<string, string> = new Map<string, string>();
    otpHeaders.set('Accept', 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8');
    const otpResp = await ArkWebApiBridge.shared().executeOtpRequest(cleanOtp, otpHeaders);
    if (otpResp.isCloudflareChallenge()) {
      return new ApiResult<CurrentUserProfile>(false, null, otpResp.status, '兑换前需要完成安全验证', true, false);
    }
    if (otpResp.status === 0) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        0,
        '无法连接到 linux.do，请检查网络后重试'
      );
    }
    if (!otpResp.targetDispatched || otpResp.responseSource !== 'target' ||
      otpResp.status < 200 || otpResp.status >= 400 || DiscourseClient.isOtpRejectedByServerBody(otpResp.body)) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        otpResp.status,
        '登录口令已失效或被拒绝，请重新授权'
      );
    }

    const userRes = DiscourseClient.parseCurrentUser(await ArkWebApiBridge.shared().executeOtpRequest());
    if (userRes.ok && userRes.data !== null) {
      const actualUser: string = userRes.data.username.trim().toLowerCase();
      if (expectedUser.length > 0 && actualUser !== expectedUser) {
        DiagnosticLogger.warn('AUTH', 'OtpExchange', 'OTP session user mismatch: expected=' + expectedUser + ' actual=' + actualUser);
        return new ApiResult<CurrentUserProfile>(
          false,
          null,
          409,
          '口令对应的账号未生效（当前仍为 @' + userRes.data.username + '），请重新授权后再试'
        );
      }
      const nextAuthCookie: string = ArkWebApiBridge.shared().getAuthCookiePair();
      if (!ArkWebApiBridge.shared().hasAuthCookie() || (expectedUser.length === 0 &&
        ArkWebApiBridge.extractCookieValue(nextAuthCookie, '_t') === ArkWebApiBridge.extractCookieValue(prevAuthCookie, '_t'))) {
        return new ApiResult<CurrentUserProfile>(false, null, 409, '登录口令未更新会话，请重新授权后再试');
      }
      DiagnosticLogger.info('AUTH', 'OtpExchange', 'Redeemed OTP session for @' + userRes.data.username);
      return userRes;
    }
    if (userRes.challengeRequired) {
      return new ApiResult<CurrentUserProfile>(false, null, userRes.status, '验证登录态前需要完成安全验证', true, false);
    }
    return new ApiResult<CurrentUserProfile>(
      false,
      null,
      userRes.status,
      userRes.errorMessage.length > 0 ? userRes.errorMessage : '口令兑换后未读取到登录态，请重试'
    );
  }

  /**
   * 兑换跨设备二维码/口令登录 v2 载荷（1:1 对齐 Android `OtpSessionExchange.kt`）
   */
  static async redeemQrLogin(payload: QrLoginPayload): Promise<ApiResult<CurrentUserProfile>> {
    return DiscourseClient.exchangeUserApiKeyOtp(payload.otp, payload.apiKey, payload.username);
  }

  private static parseJsonObject(raw: string): Record<string, Object> | null {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0 || (!trimmed.startsWith('{') && !trimmed.startsWith('['))) {
      return null;
    }
    try {
      const parsed: Object = JSON.parse(trimmed) as Object;
      return asRecord(parsed);
    } catch (_err) {
      return null;
    }
  }

  private static extractInlineUserSearchTerm(query: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const term: string = LindoDiscourseClient.extractInlineUserTerm(query);
      return term.length <= 32 ? term : '';
    }
    const trimmed: string = query.trim();
    if (trimmed.length === 0 || trimmed.includes(':') || trimmed.includes('#') || trimmed.includes(' ')) {
      return '';
    }
    const term: string = trimmed.startsWith('@') ? trimmed.slice(1).trim() : trimmed;
    if (term.length < 2 || term.length > 32) {
      return '';
    }
    return term;
  }

  private static async searchDirectoryUsersSilent(term: string, limit: number): Promise<TopicUser[]> {
    const result: ApiResult<GlobalSearchBundle> = await DiscourseClient.searchDirectoryUsers(term, limit);
    return result.data?.users ?? [];
  }

  // Combined search can ignore directory failures. The user tab needs a retry state.
  static async searchDirectoryUsers(term: string, limit: number = 20): Promise<ApiResult<GlobalSearchBundle>> {
    const clean: string = term.trim().replace(/^[@＠]+/, '').trim();
    const bundle: GlobalSearchBundle = new GlobalSearchBundle();
    if (clean.length === 0) {
      return new ApiResult<GlobalSearchBundle>(true, bundle, 200);
    }
    const cap: number = Math.max(1, Math.min(30, limit));
    const unavailable: string = '用户搜索暂不可用，请稍后重试';
    try {
      const url: string = DiscourseClient.BASE_URL + '/u/search/users.json?term=' +
        encodeURIComponent(clean) + '&include_groups=false&limit=' + cap.toString();
      const gen: number = ArkWebApiBridge.shared().getSessionGen();
      const key: string = gen.toString() + '|' + url;
      const cached = DiscourseClient.fullSearchCache.get(key);
      if (cached) {
        return new ApiResult<GlobalSearchBundle>(true, cached, 200);
      }
      const headers: Map<string, string> = new Map<string, string>([['Discourse-Background', 'true']]);
      const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, headers, true);
      if (gen !== ArkWebApiBridge.shared().getSessionGen() || resp.isPausedChallengeRead ||
        resp.isCloudflareChallenge() || resp.status < 200 || resp.status >= 300) {
        return new ApiResult<GlobalSearchBundle>(false, null, resp.status, unavailable);
      }
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      if (root === null || !Array.isArray(root['users'])) {
        return new ApiResult<GlobalSearchBundle>(false, null, resp.status, unavailable);
      }
      const rawUsers: Object[] = asArray(root['users']);
      const seen: Set<string> = new Set<string>();
      const exact: string = clean.toLowerCase();
      for (let i = 0; i < rawUsers.length; i++) {
        const rec: Record<string, Object> | null = asRecord(rawUsers[i]);
        if (rec === null) {
          continue;
        }
        const user: TopicUser = DiscourseClient.mapTopicUser(rec);
        user.username = user.username.trim();
        const name: string = user.username.toLowerCase();
        if (name.length === 0 || seen.has(name)) {
          continue;
        }
        seen.add(name);
        DiscourseClient.cacheUserAvatar(user.username, user.avatarTemplate);
        if (name === exact) {
          bundle.users.unshift(user);
        } else {
          bundle.users.push(user);
        }
      }
      bundle.users = bundle.users.slice(0, cap);
      DiscourseClient.fullSearchCache.put(key, bundle, 30000);
      return new ApiResult<GlobalSearchBundle>(true, bundle, 200);
    } catch (_err) {
      return new ApiResult<GlobalSearchBundle>(false, null, 0, unavailable);
    }
  }

  private static extractErrorMessage(resp: BridgeHttpResponse): string {
    if (resp.isPausedChallengeRead) {
      return '站点正在限流检查，请稍后重试或去验证';
    }
    const parsed: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (parsed !== null) {
      const errs: Object[] = asArray(parsed['errors']);
      if (errs.length > 0 && typeof errs[0] === 'string' && (errs[0] as string).trim().length > 0) {
        return (errs[0] as string).trim();
      }
      const single: string = readStr(parsed, 'error', '').trim();
      if (single.length > 0) {
        return single;
      }
      const msgField: string = readStr(parsed, 'message', '').trim();
      if (msgField.length > 0) {
        return msgField;
      }
    }
    if (resp.status === 413) {
      return '文件过大，超出社区上传大小限制（HTTP 413），请压缩或更换较小的文件';
    }
    if (resp.status === 415) {
      return '不支持该文件格式（HTTP 415），请更换社区允许的图片或附件类型';
    }
    if (resp.status === 429) {
      return '请求过于频繁，请稍后重试';
    }
    if (resp.status === 0 || WebBridgeContract.isLocalGatewayTransportFailure502(resp.status, resp.body)) {
      return '网络连接异常，请检查网络或重试';
    }
    return '请求失败 (HTTP ' + resp.status.toString() + ')';
  }

  private static mapCurrentUser(rec: Record<string, Object>): CurrentUserProfile {
    const profile: CurrentUserProfile = new CurrentUserProfile();
    profile.id = readNum(rec, 'id', 0);
    profile.username = readStr(rec, 'username', '');
    profile.name = readStr(rec, 'name', '');
    profile.avatarTemplate = readStr(rec, 'avatar_template', '');
    profile.animatedAvatar = readStr(rec, 'animated_avatar', '');
    profile.trustLevel = readNum(rec, 'trust_level', 0);
    profile.title = readStr(rec, 'title', '');
    profile.flairUrl = readStr(rec, 'flair_url', '');
    profile.primaryGroupName = readStr(rec, 'primary_group_name', '');
    profile.admin = readBool(rec, 'admin', false);
    profile.moderator = readBool(rec, 'moderator', false);
    profile.canInviteToForum = readBool(rec, 'can_invite_to_forum', false);
    profile.canUseTemplates = readBool(rec, 'can_use_templates', true);
    profile.unreadNotifications = readNum(rec, 'unread_notifications', 0);
    profile.unreadHighPriorityNotifications = readNum(rec, 'unread_high_priority_notifications', 0);
    profile.allUnreadNotificationsCount = readNum(rec, 'all_unread_notifications_count', 0);
    profile.unreadPrivateMessages = readNum(rec, 'unread_private_messages', 0);
    return profile;
  }

  private static mapTopicUser(rec: Record<string, Object>): TopicUser {
    const u: TopicUser = new TopicUser();
    u.id = readNum(rec, 'id', 0);
    u.username = readStr(rec, 'username', '');
    u.name = readStr(rec, 'name', '');
    u.avatarTemplate = readStr(rec, 'avatar_template', '');
    u.animatedAvatar = readStr(rec, 'animated_avatar', '');
    u.primaryGroupName = readStr(rec, 'primary_group_name', '');
    u.flairUrl = readStr(rec, 'flair_url', '');
    u.trustLevel = readNum(rec, 'trust_level', -1);
    u.admin = readBool(rec, 'admin', false);
    u.moderator = readBool(rec, 'moderator', false);
    return u;
  }

  private static mapCategory(rec: Record<string, Object>): CategoryMeta {
    const c: CategoryMeta = new CategoryMeta();
    c.id = readNum(rec, 'id', 0);
    c.name = readStr(rec, 'name', '');
    c.slug = readStr(rec, 'slug', '');
    c.colorHex = readStr(rec, 'color', '0088CC');
    c.description = stripHtmlToPlainText(readStr(rec, 'description_text', readStr(rec, 'description', '')));
    c.topicTemplate = readStr(rec, 'topic_template', '');
    c.topicCount = readNum(rec, 'topic_count', 0);
    c.parentCategoryId = readNum(rec, 'parent_category_id', 0);
    c.readRestricted = readBool(rec, 'read_restricted', false);
    return c;
  }

  private static parseTagNames(raw: Object | null | undefined): string[] {
    const rawTags: Object[] = asArray(raw);
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawTags.length; i++) {
      const tagItem: Object = rawTags[i];
      let name: string = '';
      if (typeof tagItem === 'string') {
        name = tagItem.trim();
      } else {
        const tagRec: Record<string, Object> | null = asRecord(tagItem);
        name = readNonEmptyStr(tagRec, 'name', readNonEmptyStr(tagRec, 'text', readNonEmptyStr(tagRec, 'slug', ''))).trim();
      }
      if (name.length > 0) {
        const lower: string = name.toLowerCase();
        if (!seen.has(lower)) {
          seen.add(lower);
          out.push(name);
        }
      }
    }
    return out;
  }

  private static normalizeTagList(tags: string[]): string[] {
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < tags.length; i++) {
      const clean: string = tags[i].trim();
      if (clean.length === 0) {
        continue;
      }
      const lower: string = clean.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        out.push(clean);
      }
    }
    return out;
  }

  private static mapTopicSummary(
    rec: Record<string, Object>,
    usersMap: Map<number, TopicUser>,
    privateMessages: boolean = false,
    viewerUsername: string = ''
  ): TopicSummary {
    const t: TopicSummary = new TopicSummary();
    t.id = readNum(rec, 'id', 0);
    t.title = DiscourseClient.resolveCleanTopicTitle(rec);
    t.slug = readStr(rec, 'slug', '');
    t.postsCount = readNum(rec, 'posts_count', 1);
    t.highestPostNumber = Math.max(readNum(rec, 'highest_post_number', t.postsCount), t.postsCount);
    t.lastReadPostNumber = readNum(rec, 'last_read_post_number', 0);
    t.replyCount = Math.max(0, t.postsCount - 1, readNum(rec, 'reply_count', 0));
    t.views = readNum(rec, 'views', 0);
    t.likeCount = readNum(rec, 'like_count', 0);
    t.categoryId = readNum(rec, 'category_id', 0);
    const cachedCat: CategoryMeta | undefined = DiscourseClient.categoryCache.get(t.categoryId);
    if (cachedCat !== undefined) {
      t.categoryName = cachedCat.name;
      t.categoryColorHex = cachedCat.colorHex;
    }
    t.excerpt = stripHtmlToPlainText(readStr(rec, 'excerpt', ''));
    t.pinned = readBool(rec, 'pinned', false) || readBool(rec, 'pinned_globally', false);
    t.closed = readBool(rec, 'closed', false);
    t.archived = readBool(rec, 'archived', false);
    t.unseen = readBool(rec, 'unseen', false);
    t.unreadPosts = Math.max(0, readNum(rec, 'unread_posts', readNum(rec, 'unread', readNum(rec, 'new_posts', 0))));
    t.hasAcceptedAnswer = readBool(rec, 'has_accepted_answer', false) || (asRecord(rec['accepted_answer']) !== null);
    t.bookmarked = readBool(rec, 'bookmarked', false);
    t.archetype = readStr(rec, 'archetype', '');
    if (t.archetype === 'private_message' && t.categoryName.length === 0) {
      t.categoryName = '私信';
      t.categoryColorHex = '0EA5E9';
    }
    t.createdAtIso = readStr(rec, 'created_at', '');
    t.lastPostedAtIso = readNonEmptyStr(rec, 'bumped_at', readNonEmptyStr(rec, 'last_posted_at', t.createdAtIso));

    t.tags = DiscourseClient.parseTagNames(rec['tags']);

    const posters: Object[] = asArray(rec['posters']);
    let firstPoster: TopicUser | null = null;
    let originalPoster: TopicUser | null = null;
    for (let i = 0; i < posters.length; i++) {
      const pRec: Record<string, Object> | null = asRecord(posters[i]);
      if (pRec === null) {
        continue;
      }
      const uid: number = readNum(pRec, 'user_id', 0);
      let found: TopicUser | undefined = uid > 0 ? usersMap.get(uid) : undefined;
      if (found === undefined) {
        const inlineUserRec: Record<string, Object> | null = asRecord(pRec['user']);
        if (inlineUserRec !== null) {
          found = DiscourseClient.mapTopicUser(inlineUserRec);
        }
      }
      if (found === undefined) {
        continue;
      }
      if (firstPoster === null) {
        firstPoster = found;
      }
      const desc: string = readStr(pRec, 'description', '');
      const descLower: string = desc.toLowerCase();
      if (descLower.includes('original poster') || desc.includes('原始') || descLower.includes('creator')) {
        originalPoster = found;
        break;
      }
    }
    if (privateMessages || t.archetype === 'private_message') {
      const rawParticipants: Object[] = asArray(rec['participants']);
      const viewerLower: string = viewerUsername.trim().toLowerCase();
      let counterparty: TopicUser | null = null;
      let firstParticipant: TopicUser | null = null;
      for (let i = 0; i < rawParticipants.length; i++) {
        const pRec: Record<string, Object> | null = asRecord(rawParticipants[i]);
        if (pRec === null) {
          continue;
        }
        const uid: number = readNum(pRec, 'user_id', 0);
        const found: TopicUser | undefined = uid > 0 ? usersMap.get(uid) : undefined;
        if (found === undefined) {
          continue;
        }
        if (firstParticipant === null) {
          firstParticipant = found;
        }
        if (viewerLower.length > 0 && found.username.trim().toLowerCase() !== viewerLower && counterparty === null) {
          counterparty = found;
        }
      }
      if (counterparty !== null) {
        t.originalPoster = counterparty;
      } else if (originalPoster !== null) {
        t.originalPoster = originalPoster;
      } else if (firstParticipant !== null) {
        t.originalPoster = firstParticipant;
      } else if (firstPoster !== null) {
        t.originalPoster = firstPoster;
      }
    } else if (originalPoster !== null) {
      t.originalPoster = originalPoster;
    } else if (firstPoster !== null) {
      t.originalPoster = firstPoster;
    }
    if (t.originalPoster === null) {
      const lastPosterName: string = readStr(rec, 'last_poster_username', '').trim();
      if (lastPosterName.length > 0) {
        const fallbackOp: TopicUser = new TopicUser();
        fallbackOp.username = lastPosterName;
        fallbackOp.name = lastPosterName;
        t.originalPoster = fallbackOp;
      }
    }
    return t;
  }

  private static mapPoll(pollRec: Record<string, Object>, myVotes: string[]): PollModel {
    const m: PollModel = new PollModel();
    m.name = readStr(pollRec, 'name', 'poll');
    const pType: string = readStr(pollRec, 'type', 'regular');
    m.pollType = pType === 'multiple' ? 'multiple' : 'regular';
    m.status = readStr(pollRec, 'status', 'open');
    m.voters = readNum(pollRec, 'voters', 0);
    m.resultsMode = readStr(pollRec, 'results', 'always');
    m.myVotes = myVotes.slice();
    const rawOpts: Object[] = asArray(pollRec['options']);
    for (let i = 0; i < rawOpts.length; i++) {
      const oRec: Record<string, Object> | null = asRecord(rawOpts[i]);
      if (oRec === null) {
        continue;
      }
      const rawOid: Object | undefined = oRec['id'];
      const oid: string = typeof rawOid === 'string'
        ? rawOid.trim()
        : (typeof rawOid === 'number' && Number.isFinite(rawOid) ? rawOid.toString() : '');
      const htmlText: string = stripHtmlToPlainText(readStr(oRec, 'html', ''));
      const votes: number = readNum(oRec, 'votes', 0);
      if (oid.length > 0) {
        m.options.push(new PollOptionModel(oid, htmlText, votes));
      }
    }
    return m;
  }

  private static mapPostItem(rec: Record<string, Object>): PostItem {
    const p: PostItem = new PostItem();
    p.id = readNum(rec, 'id', 0);
    p.topicId = readNum(rec, 'topic_id', 0);
    p.postNumber = readNum(rec, 'post_number', 1);
    p.userId = readNum(rec, 'user_id', 0);
    p.username = readStr(rec, 'username', '');
    p.displayName = readStr(rec, 'name', '').trim().length > 0 ? readStr(rec, 'name', '') : p.username;
    p.avatarTemplate = readStr(rec, 'avatar_template', '');
    p.animatedAvatar = readStr(rec, 'animated_avatar', '');
    p.primaryGroupName = readStr(rec, 'primary_group_name', '');
    p.flairUrl = readStr(rec, 'flair_url', '');
    p.userTitle = readStr(rec, 'user_title', '');
    p.trustLevel = readNum(rec, 'trust_level', -1);
    p.moderator = readBool(rec, 'moderator', false);
    p.admin = readBool(rec, 'admin', false);
    p.version = readNum(rec, 'version', 1);
    p.postType = readNum(rec, 'post_type', 1);
    p.actionCode = readStr(rec, 'action_code', '');
    p.createdAtIso = readStr(rec, 'created_at', '');
    p.cookedHtml = readStr(rec, 'cooked', '');
    p.segments = parseCookedSegments(p.cookedHtml);
    p.replyToPostNumber = readNum(rec, 'reply_to_post_number', 0);
    const replyUserRec: Record<string, Object> | null = asRecord(rec['reply_to_user']);
    p.replyToUsername = readStr(replyUserRec, 'username', '');
    p.replyToAvatarTemplate = readStr(replyUserRec, 'avatar_template', '');
    p.replyCount = readNum(rec, 'reply_count', 0);
    p.isAcceptedAnswer = readBool(rec, 'accepted_answer', false);
    p.canAcceptAnswer = readBool(rec, 'can_accept_answer', false) || readBool(rec, 'can_unaccept_answer', false);
    p.bookmarked = readBool(rec, 'bookmarked', false);
    p.bookmarkId = readNum(rec, 'bookmark_id', 0);
    p.bookmarkName = readStr(rec, 'bookmark_name', '');
    p.bookmarkReminderAtIso = readStr(rec, 'bookmark_reminder_at', '');
    p.isRead = readBool(rec, 'read', false);
    p.canViewEditHistory = readBool(rec, 'can_view_edit_history', false);
    p.editReason = readStr(rec, 'edit_reason', '');
    p.yours = readBool(rec, 'yours', false);
    p.canEdit = readBool(rec, 'can_edit', p.yours);
    p.canDelete = readBool(rec, 'can_delete', false);
    p.deletedAtIso = readStr(rec, 'deleted_at', '');
    p.canBoost = readBool(rec, 'can_boost', false);
    p.userSignature = readStr(rec, 'user_signature', '').trim();

    const rawBoosts: Object[] = asArray(rec['boosts']);
    for (let i = 0; i < rawBoosts.length; i++) {
      const bRec: Record<string, Object> | null = asRecord(rawBoosts[i]);
      if (bRec === null) {
        continue;
      }
      const bid: number = readNum(bRec, 'id', 0);
      if (bid <= 0) {
        continue;
      }
      const chip: PostBoostChip = new PostBoostChip();
      chip.id = bid;
      const cookedBoost: string = readStr(bRec, 'cooked', '').trim();
      const rawBoost: string = readStr(bRec, 'raw', '').trim();
      chip.cookedHtml = cookedBoost.length > 0 ? cookedBoost : rawBoost;
      let stripped: string = stripHtmlToPlainText(cookedBoost).trim();
      if (stripped.length === 0 && cookedBoost.length > 0) {
        const emojiAlt: string = cookedBoost
          .replace(/<img\b[^>]*?(?:title|alt)="([^"]+)"[^>]*>/gi, '$1')
          .replace(/<[^>]+>/g, '')
          .trim();
        stripped = emojiAlt;
      }
      chip.raw = stripped.length > 0 ? stripped : rawBoost;
      const bUser: Record<string, Object> | null = asRecord(bRec['user']);
      chip.userId = readPositiveNum(bUser, 'id', readNum(bRec, 'user_id', 0));
      chip.username = readNonEmptyStr(bUser, 'username', readNonEmptyStr(bRec, 'username', ''));
      chip.displayName = readStr(bUser, 'name', '');
      chip.avatarTemplate = readNonEmptyStr(bUser, 'avatar_template', readNonEmptyStr(bRec, 'avatar_template', ''));
      chip.createdAtIso = readStr(bRec, 'created_at', '');
      chip.canDelete = readBool(bRec, 'can_delete', false);
      if (chip.raw.length > 0 || chip.cookedHtml.length > 0) {
        p.boosts.push(chip);
      }
    }

    const rawBadges: Object[] = asArray(rec['badges_granted']);
    const seenBadges: Set<number> = new Set<number>();
    for (let i = 0; i < rawBadges.length; i++) {
      const itemVal: Object = rawBadges[i];
      if (typeof itemVal === 'number' && Number.isFinite(itemVal) && itemVal > 0) {
        continue;
      }
      const bgRec: Record<string, Object> | null = asRecord(itemVal);
      if (bgRec === null) {
        continue;
      }
      const nestedBadge: Record<string, Object> | null = asRecord(bgRec['badge']);
      const bObj: Record<string, Object> = nestedBadge ?? bgRec;
      const badgeId: number = nestedBadge !== null
        ? readPositiveNum(nestedBadge, 'id', readPositiveNum(bgRec, 'badge_id', 0))
        : readPositiveNum(bgRec, 'badge_id', readPositiveNum(bgRec, 'id', 0));
      if (badgeId > 0 && !seenBadges.has(badgeId)) {
        seenBadges.add(badgeId);
        const gb: GrantedBadgeItem = new GrantedBadgeItem();
        gb.id = badgeId;
        gb.name = readStr(bObj, 'name', '');
        gb.badgeTypeId = readNum(bObj, 'badge_type_id', 3);
        gb.imageUrl = readStr(bObj, 'image_url', '');
        gb.iconName = readStr(bObj, 'icon', '');
        p.authorBadges.push(gb);
      }
    }

    const actions: Object[] = asArray(rec['actions_summary']);
    let foundLikeAction: boolean = false;
    let serverCanLike: boolean = true;
    for (let i = 0; i < actions.length; i++) {
      const act: Record<string, Object> | null = asRecord(actions[i]);
      if (act !== null && readNum(act, 'id', 0) === 2) {
        foundLikeAction = true;
        p.likeCount = readNum(act, 'count', 0);
        p.likedByMe = readBool(act, 'acted', false);
        if (act['can_act'] !== undefined) {
          serverCanLike = readBool(act, 'can_act', true);
        }
        break;
      }
    }
    p.canLike = p.yours ? false : (foundLikeAction ? serverCanLike : true);

    const rawReactions: Object[] = asArray(rec['reactions']);
    let reactionSum: number = 0;
    for (let i = 0; i < rawReactions.length; i++) {
      const rRec: Record<string, Object> | null = asRecord(rawReactions[i]);
      if (rRec !== null) {
        const rid: string = readStr(rRec, 'id', '');
        const rcnt: number = readNum(rRec, 'count', 0);
        if (rid.length > 0 && rcnt > 0) {
          p.reactions.push(new PostReactionChip(rid, rcnt));
          reactionSum += rcnt;
        }
      }
    }
    if (reactionSum > 0) {
      p.likeCount = Math.max(p.likeCount, reactionSum);
    } else if (p.likeCount > 0 && p.reactions.length === 0) {
      p.reactions.push(new PostReactionChip('heart', p.likeCount));
    }
    const curReact: Record<string, Object> | null = asRecord(rec['current_user_reaction']);
    if (curReact !== null) {
      p.myReactionId = readStr(curReact, 'id', '');
      if (p.myReactionId === 'heart') {
        p.likedByMe = true;
      }
    }

    const rawPolls: Object[] = asArray(rec['polls']);
    const pollVotesRec: Record<string, Object> | null = asRecord(rec['polls_votes']);
    for (let i = 0; i < rawPolls.length; i++) {
      const pr: Record<string, Object> | null = asRecord(rawPolls[i]);
      if (pr === null) {
        continue;
      }
      const pName: string = readStr(pr, 'name', 'poll');
      const vArr: Object[] = pollVotesRec !== null ? asArray(pollVotesRec[pName]) : [];
      const myVotes: string[] = [];
      for (let j = 0; j < vArr.length; j++) {
        const vv: Object = vArr[j];
        if (typeof vv === 'string' && vv.trim().length > 0) {
          myVotes.push(vv.trim());
        } else if (typeof vv === 'number' && Number.isFinite(vv)) {
          myVotes.push(vv.toString());
        }
      }
      p.polls.push(DiscourseClient.mapPoll(pr, myVotes));
    }

    return p;
  }
}
