import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { QrLoginCodec, QrLoginPayload } from '../auth/QrLoginCodec';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { SessionStore } from '../storage/SessionStore';
import { DirectChatUnread } from './DirectChatUnread';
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
  shortUrl: string = '';
  url: string = '';
  originalFilename: string = '';
  width: number = 0;
  height: number = 0;
  humanFilesize: string = '';
}

/**
 * LINUX DO / Discourse API 客户端（全链路经 `ArkWebApiBridge` 同源发出）。
 */
export class DiscourseClient {
  private static readonly BASE_URL: string = 'https://linux.do';
  private static readonly MAX_LOCAL_READ_NOTIF_IDS: number = 1000;
  private static readonly MAX_USER_AVATAR_CACHE: number = 500;
  private static readonly POST_FLOOR_READABLE_NOTIF_TYPES: Set<number> = new Set<number>([
    1, 2, 3, 6, 9, 15, 17, 36, 37, 38, 801, 802
  ]);
  private static readonly CONSOLIDATED_NOTIF_ACTOR_RE: RegExp =
    /^(\d+)\s*(?:个|条|位|次)?\s*(?:新)?(?:回复|消息|用户|人|发言|赞|replies|users|messages|notifications).*$/i;
  private static categoryCache: Map<number, CategoryMeta> = new Map<number, CategoryMeta>();
  private static followFeedCursors: Map<string, string> = new Map<string, string>();
  private static userAvatarCache: Map<string, string> = new Map<string, string>();
  private static locallyReadNotifIds: Set<number> = new Set<number>();
  private static pendingMarkReadQueue: number[] = [];
  private static pendingMarkReadSet: Set<number> = new Set<number>();
  private static markReadDraining: boolean = false;
  private static serverRateLimitUntilMs: number = 0;
  private static topicReadFloorListener: ((topicId: number, maxFloor: number) => void) | null = null;
  private static base64Helper: util.Base64Helper = new util.Base64Helper();

  static setTopicReadFloorListener(listener: ((topicId: number, maxFloor: number) => void) | null): void {
    DiscourseClient.topicReadFloorListener = listener;
  }

  static clearAccountScopedCaches(): void {
    DiscourseClient.categoryCache.clear();
    DiscourseClient.followFeedCursors.clear();
    DiscourseClient.locallyReadNotifIds.clear();
    DiscourseClient.pendingMarkReadQueue = [];
    DiscourseClient.pendingMarkReadSet.clear();
    DiscourseClient.serverRateLimitUntilMs = 0;
  }

  static cacheUserAvatar(username: string, avatarTemplate: string): void {
    const key: string = username.trim().toLowerCase();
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
    const key: string = username.trim().toLowerCase();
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

  static async resolveUserAvatarTemplate(username: string): Promise<string> {
    const clean: string = username.trim();
    if (clean.length === 0 || clean.toLowerCase() === 'linuxdo_user') {
      return '';
    }
    const cached: string = DiscourseClient.getCachedUserAvatar(clean);
    if (cached.length > 0) {
      return cached;
    }
    const url: string = DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(clean) + '.json';
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      url,
      new Map<string, string>([['Discourse-Background', 'true']]),
      true
    );
    if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
      return '';
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const uRec: Record<string, Object> | null = asRecord(root !== null ? root['user'] : null);
    const tpl: string = readStr(uRec, 'avatar_template', '').trim();
    if (tpl.length > 0) {
      DiscourseClient.cacheUserAvatar(clean, tpl);
    }
    return tpl;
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

  private static enqueueAutoMarkNotificationRead(notificationId: number): void {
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

  private static async drainPendingMarkReadQueue(): Promise<void> {
    if (DiscourseClient.markReadDraining) {
      return;
    }
    DiscourseClient.markReadDraining = true;
    try {
      while (DiscourseClient.pendingMarkReadQueue.length > 0) {
        if (ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() || DiscourseClient.getServerRateLimitUntilMs() > Date.now()) {
          break;
        }
        const id: number = DiscourseClient.pendingMarkReadQueue.shift() ?? 0;
        if (id <= 0) {
          continue;
        }
        const res: ApiResult<boolean> = await DiscourseClient.markNotificationRead(id, true);
        if (res.ok) {
          DiscourseClient.pendingMarkReadSet.delete(id);
        } else {
          // 失败时撤回本地已读标记，防止与服务端永久不同步
          DiscourseClient.pendingMarkReadSet.delete(id);
          DiscourseClient.locallyReadNotifIds.delete(id);
          if (res.challengeRequired || res.status === 429) {
            break;
          }
        }
        if (DiscourseClient.pendingMarkReadQueue.length > 0) {
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => resolve(), 350);
          });
        }
      }
    } finally {
      DiscourseClient.markReadDraining = false;
    }
  }

  static overlayNotificationReadStates(
    items: NotificationItem[],
    confirmedFloorMap: Map<number, number>
  ): NotificationItem[] {
    if (items.length === 0) {
      return items;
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
    const now: number = Date.now();
    if (DiscourseClient.serverRateLimitUntilMs > 0 && now >= DiscourseClient.serverRateLimitUntilMs) {
      DiscourseClient.serverRateLimitUntilMs = 0;
    }
    const engineUntil: number = NetworkPolicyEngine.getServerRateLimitUntilMs(now);
    return engineUntil > DiscourseClient.serverRateLimitUntilMs ? engineUntil : DiscourseClient.serverRateLimitUntilMs;
  }

  static getCfBlockUntilMs(): number {
    return NetworkPolicyEngine.getCfBlockUntilMs(Date.now());
  }

  static prepareForManualRecovery(): void {
    DiscourseClient.serverRateLimitUntilMs = 0;
    NetworkPolicyEngine.prepareForManualRecovery();
    ArkWebApiBridge.shared().clearManualRecoveryCooldowns();
  }

  private static buildLocalRateLimitResponse(untilMs: number, nowMs: number): BridgeHttpResponse {
    const remainSec: number = Math.max(1, Math.ceil((untilMs - nowMs) / 1000));
    const secStr: string = remainSec.toString();
    const body: string = '{"errors":["请求过于频繁，请 ' + secStr + ' 秒后再试"],"extras":{"wait_seconds":' + secStr + '}}';
    return new BridgeHttpResponse(429, body, '', secStr);
  }

  private static async executeReadHttp(
    url: string,
    headers?: Map<string, string>,
    isBackground: boolean = false,
    referer: string = ''
  ): Promise<BridgeHttpResponse> {
    const now: number = Date.now();
    const untilMs: number = DiscourseClient.getServerRateLimitUntilMs();
    if (untilMs > now) {
      if (isBackground || NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now)) {
        if (isBackground) {
          return DiscourseClient.buildLocalRateLimitResponse(untilMs, now);
        }
      }
      if (!isBackground) {
        if (!NetworkPolicyEngine.tryAcquireForegroundRateLimitProbe(now)) {
          return DiscourseClient.buildLocalRateLimitResponse(untilMs, now);
        }
        let probeFailedWith429: boolean = false;
        try {
          const probeResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
            url,
            'GET',
            headers,
            '',
            false,
            referer
          );
          probeFailedWith429 = probeResp.status === 429 && !probeResp.isCloudflareChallenge();
          DiscourseClient.noteHttpRateLimit(probeResp, false, false);
          return probeResp;
        } finally {
          NetworkPolicyEngine.releaseForegroundRateLimitProbe(probeFailedWith429);
        }
      }
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      url,
      'GET',
      headers,
      '',
      isBackground,
      referer
    );
    DiscourseClient.noteHttpRateLimit(resp, false, isBackground);
    return resp;
  }

  private static noteHttpRateLimit(
    resp: BridgeHttpResponse,
    isWrite: boolean = false,
    isBackground: boolean = false
  ): number {
    const now: number = Date.now();
    if (resp.status >= 200 && resp.status < 300) {
      if (!isWrite && !isBackground) {
        if (DiscourseClient.serverRateLimitUntilMs > 0 || NetworkPolicyEngine.getServerRateLimitUntilMs(now) > now) {
          DiscourseClient.serverRateLimitUntilMs = 0;
          NetworkPolicyEngine.prepareForManualRecovery();
        }
      }
      return 0;
    }
    if (resp.isCloudflareChallenge()) {
      // ArkWebApiBridge already escalates CF challenges into NetworkPolicyEngine.noteCfChallenge()
      // only when Cf429AdaptiveClassifier moves past short_cooldown; never override that here.
      return 0;
    }
    if (resp.status !== 429) {
      return 0;
    }
    const parsedWaitMs: number = NetworkPolicyEngine.parseRetryAfterMs(resp.retryAfter, '', resp.body, now);
    // Action-specific Discourse JSON 429s on writes (e.g. daily like/post cooldowns) must never poison global read cooldown.
    const isActionOnlyWrite429: boolean = isWrite && resp.body.trim().startsWith('{');
    if (isActionOnlyWrite429) {
      return parsedWaitMs;
    }
    const effectiveWaitMs: number = parsedWaitMs > 0 ? Math.min(300000, parsedWaitMs) : 10000;
    NetworkPolicyEngine.recordServerRateLimit(effectiveWaitMs);
    const nextUntil: number = now + effectiveWaitMs;
    if (nextUntil > DiscourseClient.serverRateLimitUntilMs) {
      DiscourseClient.serverRateLimitUntilMs = nextUntil;
    }
    return parsedWaitMs > 0 ? parsedWaitMs : effectiveWaitMs;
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
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/session/current.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 404) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '当前未登录', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const userRec: Record<string, Object> | null = asRecord(root !== null ? root['current_user'] : null);
    if (userRec === null) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    const profile: CurrentUserProfile = DiscourseClient.mapCurrentUser(userRec);
    if (profile.id <= 0 || profile.username.length === 0 || profile.username.trim().toLowerCase() === 'linuxdo_user') {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    ArkWebApiBridge.shared().setCsrfOwner(profile.username);
    await ArkWebApiBridge.shared().persistAuthCookiesToStore();
    return new ApiResult<CurrentUserProfile>(true, profile, resp.status);
  }

  static async fetchCategories(): Promise<ApiResult<CategoryMeta[]>> {
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(
      DiscourseClient.BASE_URL + '/categories.json?include_subcategories=true',
      undefined,
      false
    );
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
    isBackground: boolean = false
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
        isBackground
      );
      if (resp.status === 404 && !resp.isCloudflareChallenge()) {
        const offsetParam: string = cleanPage > 0 ? ('?offset=' + (cleanPage * 20).toString()) : '';
        resp = await DiscourseClient.executeReadHttp(
          DiscourseClient.BASE_URL + '/u/' + encodedUser + '/follow/feed.json' + offsetParam,
          hdrs,
          isBackground
        );
        if (resp.status === 404 && !resp.isCloudflareChallenge()) {
          const pageQuery: string = cleanPage > 0 ? ('?no_definitions=true&page=' + cleanPage.toString()) : '?no_definitions=true';
          resp = await DiscourseClient.executeReadHttp(
            DiscourseClient.BASE_URL + '/follow.json' + pageQuery,
            hdrs,
            isBackground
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

    const sortSuffix: string = (sort === 'top' || sort === 'new' || sort === 'unread')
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
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
    return DiscourseClient.parseTopicListResponse(resp, cleanPage);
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
    return DiscourseClient.parseTopicListResponse(resp, page);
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

  private static parseTopicListResponse(resp: BridgeHttpResponse, page: number): ApiResult<FeedPageResult> {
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
      pageResult.topics.push(DiscourseClient.mapTopicSummary(tRec, usersMap));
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
    let url: string = DiscourseClient.BASE_URL + '/t/' + topicId.toString();
    if (targetPostNumber > 1) {
      url += '/' + targetPostNumber.toString();
    }
    url += '.json?track_visit=' + (trackVisit ? 'true' : 'false');
    if (onlyOpUsername.trim().length > 0) {
      url += '&username_filters=' + encodeURIComponent(onlyOpUsername.trim());
    }
    if (summaryFilter) {
      url += '&filter=summary';
    }

    let hdrs: Map<string, string> | undefined = undefined;
    if (trackVisit) {
      hdrs = new Map<string, string>();
      hdrs.set('Discourse-Track-View', '1');
      hdrs.set('Discourse-Track-View-Topic-Id', topicId.toString());
    }

    let resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, hdrs, isBackground);
    if (
      trackVisit &&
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
    return new ApiResult<PostItem>(true, DiscourseClient.mapPostItem(root), resp.status);
  }

  static async fetchPostReplies(postId: number): Promise<ApiResult<PostItem[]>> {
    const url: string = DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '/replies.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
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
    DiscourseClient.noteHttpRateLimit(resp);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '发送前需要完成安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp), false, resp.status === 401);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<PostItem>(true, null, resp.status);
    }
    if (readStr(root, 'action', '').toLowerCase() === 'enqueued') {
      return new ApiResult<PostItem>(true, null, resp.status, '内容已提交审核，通过后将显示');
    }
    const postRec: Record<string, Object> | null = asRecord(root['post']) ?? root;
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
    DiscourseClient.noteHttpRateLimit(resp);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '发布前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root !== null && readStr(root, 'action', '').toLowerCase() === 'enqueued') {
      return new ApiResult<number>(true, 0, resp.status, '话题已提交审核，通过后将发布');
    }
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    const createdTopicId: number = readNum(postRec, 'topic_id', readNum(root, 'topic_id', 0));
    return new ApiResult<number>(true, createdTopicId, resp.status);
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
    DiscourseClient.noteHttpRateLimit(resp);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '发送前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (
      root !== null &&
      (readStr(root, 'action', '').toLowerCase() === 'enqueued' || asRecord(root['pending_post']) !== null)
    ) {
      return new ApiResult<number>(true, 0, resp.status, '私信已提交审核，通过后将发送');
    }
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null);
    return new ApiResult<number>(true, readPositiveNum(postRec, 'topic_id', readPositiveNum(root, 'topic_id', 0)), resp.status);
  }

  static async fetchPostById(postId: number): Promise<ApiResult<PostItem>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null) ?? root;
    if (postRec === null) {
      return new ApiResult<PostItem>(false, null, resp.status, '帖子不存在');
    }
    return new ApiResult<PostItem>(true, DiscourseClient.mapPostItem(postRec), resp.status);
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

  static async editTopicMeta(
    topicId: number,
    title: string,
    categoryId: number,
    tags: string[]
  ): Promise<ApiResult<boolean>> {
    const bodyParts: string[] = [
      'title=' + encodeURIComponent(title.trim())
    ];
    if (categoryId > 0) {
      bodyParts.push('category_id=' + encodeURIComponent(categoryId.toString()));
      const cleanTags: string[] = DiscourseClient.normalizeTagList(tags);
      if (cleanTags.length === 0) {
        bodyParts.push('tags[0]=');
      } else {
        for (let i = 0; i < cleanTags.length; i++) {
          bodyParts.push('tags[' + i.toString() + ']=' + encodeURIComponent(cleanTags[i]));
        }
      }
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/-/' + topicId.toString() + '.json',
      'PUT',
      undefined,
      bodyParts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '更新话题前需要完成安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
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
    DiscourseClient.noteHttpRateLimit(resp);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<PostItem>(false, null, resp.status, '编辑前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<PostItem>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const postRec: Record<string, Object> | null = asRecord(root !== null ? root['post'] : null) ?? root;
    return new ApiResult<PostItem>(true, postRec !== null ? DiscourseClient.mapPostItem(postRec) : null, resp.status);
  }

  static async deletePost(postId: number): Promise<ApiResult<boolean>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + postId.toString() + '.json',
      'DELETE'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async uploadMediaBytes(fileName: string, mimeType: string, bytes: Uint8Array): Promise<ApiResult<UploadMediaResult>> {
    const b64: string = DiscourseClient.base64Helper.encodeToStringSync(bytes);
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().uploadMultipartBase64(fileName, mimeType, b64);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, '上传前需要完成安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<UploadMediaResult>(false, null, resp.status, '上传响应异常');
    }
    const out: UploadMediaResult = new UploadMediaResult();
    out.shortUrl = readStr(root, 'short_url', '');
    out.url = readStr(root, 'url', '');
    out.originalFilename = readStr(root, 'original_filename', fileName);
    out.width = readNum(root, 'width', 0);
    out.height = readNum(root, 'height', 0);
    out.humanFilesize = readStr(root, 'human_filesize', '');
    return new ApiResult<UploadMediaResult>(true, out, resp.status);
  }

  static async togglePostLike(postId: number, currentlyLiked: boolean): Promise<ApiResult<boolean>> {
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
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, !currentlyLiked, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async toggleReaction(postId: number, reactionId: string, currentlyReacted: boolean): Promise<ApiResult<boolean>> {
    const cleaned: string = reactionId.trim().replace(/^:/, '').replace(/:$/, '').trim();
    const cleanReaction: string = cleaned.length > 0 ? cleaned : 'heart';
    const url: string = DiscourseClient.BASE_URL + '/discourse-reactions/posts/' + postId.toString() +
      '/custom-reactions/' + encodeURIComponent(cleanReaction) + '/toggle.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'PUT', undefined, '');
    if (resp.status === 404 && cleanReaction === 'heart') {
      return await DiscourseClient.togglePostLike(postId, currentlyReacted);
    }
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
      if (root !== null && root['current_user_reaction'] !== undefined) {
        const curRec: Record<string, Object> | null = asRecord(root['current_user_reaction']);
        const curId: string = readStr(curRec, 'id', '').trim();
        return new ApiResult<boolean>(true, curId === cleanReaction, resp.status);
      }
      return new ApiResult<boolean>(true, !currentlyReacted, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async toggleTopicBookmark(topicId: number, currentlyBookmarked: boolean): Promise<ApiResult<boolean>> {
    const endpoint: string = currentlyBookmarked ? '/remove_bookmarks.json' : '/bookmark.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/' + topicId.toString() + endpoint,
      'PUT',
      undefined,
      ''
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, !currentlyBookmarked, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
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
        return new ApiResult<number>(true, 0, delResp.status);
      }
      return new ApiResult<number>(false, null, delResp.status, DiscourseClient.extractErrorMessage(delResp));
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
    return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async setTopicNotificationLevel(topicId: number, level: number): Promise<ApiResult<number>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/' + topicId.toString() + '/notifications.json',
      'POST',
      undefined,
      'notification_level=' + encodeURIComponent(level.toString())
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<number>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<number>(true, level, resp.status);
    }
    return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async archivePrivateMessage(topicId: number, archived: boolean = true): Promise<ApiResult<boolean>> {
    if (topicId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效私信话题');
    }
    const action: string = archived ? 'archive-message.json' : 'move-to-inbox.json';
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/t/' + topicId.toString() + '/' + action,
      'PUT',
      undefined,
      ''
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, archived, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async fetchTopicAiSummary(topicId: number): Promise<ApiResult<string>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/discourse-ai/summarization/t/' + topicId.toString() + '.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<string>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<string>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const aiRec: Record<string, Object> | null = asRecord(root !== null ? root['ai_topic_summary'] : null);
    const text: string = readStr(aiRec, 'summarized_text', '');
    if (text.length === 0) {
      return new ApiResult<string>(false, null, resp.status, '暂未生成 AI 摘要');
    }
    return new ApiResult<string>(true, text, resp.status);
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
      return new ApiResult<PollModel>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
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
      return new ApiResult<PollModel>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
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
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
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
    timings: Map<number, number>
  ): Promise<TimingsSendResult> {
    if (topicId <= 0 || timings.size === 0) {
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
      'topic_time=' + encodeURIComponent(Math.min(360000, Math.max(450, Math.round(topicTimeMs))).toString())
    ];
    let maxReportedFloor: number = 0;
    timings.forEach((ms: number, postNumber: number) => {
      if (postNumber > maxReportedFloor && ms >= 450) {
        maxReportedFloor = postNumber;
      }
      parts.push(
        encodeURIComponent('timings[' + postNumber.toString() + ']') + '=' +
          encodeURIComponent(Math.min(360000, Math.max(450, Math.round(ms))).toString())
      );
    });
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
      DiscourseClient.BASE_URL + '/t/' + topicId.toString()
    );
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
      const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(resp.retryAfter, '', resp.body, Date.now());
      return {
        ok: false,
        rateLimited: true,
        challengeRequired: false,
        retryAfterMs: waitMs,
        transientError: false
      };
    }
    if (resp.status >= 200 && resp.status < 300) {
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
    const isTransient: boolean = resp.status === 0 || resp.status === 408 || (resp.status >= 500 && resp.status <= 599);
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
      const slugTitle: string = (item.slug.trim().length > 0 && item.slug.trim() !== 'topic')
        ? item.slug.trim().replace(/-/g, ' ')
        : '';

      if (rawTopicTitle.length > 0) {
        item.fancyTitle = stripHtmlToPlainText(rawTopicTitle);
      } else if (item.badgeName.length > 0) {
        item.fancyTitle = item.badgeName;
      } else if (chatChannelTitle.length > 0) {
        item.fancyTitle = chatChannelTitle;
      } else if (groupName.length > 0) {
        item.fancyTitle = item.count > 1
          ? ('群组 ' + groupName + '（' + item.count.toString() + ' 条消息）')
          : ('群组 ' + groupName);
      } else if (customMessage.length > 0) {
        item.fancyTitle = stripHtmlToPlainText(customMessage);
      } else if (slugTitle.length > 0) {
        item.fancyTitle = slugTitle;
      } else if (item.topicId > 0) {
        item.fancyTitle = '话题 #' + item.topicId.toString();
      } else {
        item.fancyTitle = '';
      }

      const rawExcerpt: string = readNonEmptyStr(
        dataRec,
        'excerpt',
        readNonEmptyStr(
          nRec,
          'excerpt',
          readNonEmptyStr(
            dataRec,
            'chat_message',
            readNonEmptyStr(dataRec, 'original_post_excerpt', customMessage)
          )
        )
      ).trim();
      item.displayExcerpt = rawExcerpt.length > 0 ? stripHtmlToPlainText(rawExcerpt) : item.fancyTitle;
      items.push(item);
    }
    return items;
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
    DiscourseClient.noteHttpRateLimit(resp, true, isBackground);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async markAllNotificationsRead(): Promise<ApiResult<boolean>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/notifications/mark-read.json',
      'PUT',
      undefined,
      ''
    );
    DiscourseClient.noteHttpRateLimit(resp, true, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }


  static async searchTopics(query: string): Promise<ApiResult<TopicSummary[]>> {
    const trimmed: string = query.trim();
    if (trimmed.length === 0) {
      return new ApiResult<TopicSummary[]>(true, [], 200);
    }
    const url: string = DiscourseClient.BASE_URL + '/search.json?q=' + encodeURIComponent(trimmed);
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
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
    const resp: BridgeHttpResponse = await DiscourseClient.executeReadHttp(url, undefined, false);
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<GlobalSearchBundle>(false, null, resp.status, '需要完成站点安全验证', true, false);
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
    for (let i = 0; i < rawUsers.length; i++) {
      const uRec: Record<string, Object> | null = asRecord(rawUsers[i]);
      if (uRec !== null) {
        bundle.users.push(DiscourseClient.mapTopicUser(uRec));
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
    return new ApiResult<GlobalSearchBundle>(true, bundle, resp.status);
  }

  static async searchMentionUsers(term: string): Promise<TopicUser[]> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/search/users.json?term=' + encodeURIComponent(term) + '&limit=8',
      'GET'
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

  static async searchTags(query: string, categoryId: number, selectedTags: string[] = []): Promise<string[]> {
    let url: string = DiscourseClient.BASE_URL + '/tags/filter/search.json?q=' + encodeURIComponent(query) + '&filterForInput=true&prioritizeRecentTags=true&limit=24';
    if (categoryId > 0) {
      url += '&categoryId=' + categoryId.toString();
    }
    for (let i = 0; i < selectedTags.length; i++) {
      const st: string = selectedTags[i].trim();
      if (st.length > 0) {
        url += '&selected_tags[]=' + encodeURIComponent(st);
      }
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
    if (resp.status < 200 || resp.status >= 300) {
      return [];
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    const results: Object[] = asArray(root !== null ? root['results'] : null);
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < results.length; i++) {
      const rec: Record<string, Object> | null = asRecord(results[i]);
      if (rec === null || readBool(rec, 'disabled', false)) {
        continue;
      }
      const name: string = readNonEmptyStr(rec, 'name', readNonEmptyStr(rec, 'text', readNonEmptyStr(rec, 'id', ''))).trim();
      if (name.length > 0) {
        const low: string = name.toLowerCase();
        if (!seen.has(low)) {
          seen.add(low);
          out.push(name);
        }
      }
    }
    return out;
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
    card.flairUrl = readStr(uRec, 'flair_url', '');
    card.primaryGroupName = readStr(uRec, 'primary_group_name', '');
    card.trustLevel = readNum(uRec, 'trust_level', 0);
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

  static async toggleFollowUser(username: string, follow: boolean): Promise<ApiResult<boolean>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/follow/' + encodeURIComponent(username) + '.json',
      follow ? 'PUT' : 'DELETE',
      undefined,
      ''
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, follow, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, follow ? '关注失败，请稍后重试' : '取消关注失败，请稍后重试');
  }

  static async fetchUserActions(username: string, filter: string, offset: number): Promise<ApiResult<UserActivityRow[]>> {
    let url: string = DiscourseClient.BASE_URL + '/user_actions.json?offset=' + offset.toString() +
      '&username=' + encodeURIComponent(username);
    if (filter.length > 0) {
      url += '&filter=' + encodeURIComponent(filter);
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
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

  static async fetchUserBadges(username: string): Promise<ApiResult<GrantedBadgeItem[]>> {
    const cleanUser: string = username.trim();
    const isUserQuery: boolean = cleanUser.length > 0;
    const url: string = isUserQuery
      ? DiscourseClient.BASE_URL + '/user-badges/' + encodeURIComponent(cleanUser) + '.json?grouped=true'
      : DiscourseClient.BASE_URL + '/badges.json';
    let resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
    if (isUserQuery && !resp.isCloudflareChallenge() && (resp.status === 404 || resp.status === 400)) {
      resp = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/user_badges.json?username=' + encodeURIComponent(cleanUser) + '&grouped=true',
        'GET'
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
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async fetchReadTopics(page: number = 0): Promise<ApiResult<TopicSummary[]>> {
    let url: string = DiscourseClient.BASE_URL + '/read.json';
    if (page > 0) {
      url += '?page=' + page.toString();
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(url, 'GET');
    const parsed: ApiResult<FeedPageResult> = DiscourseClient.parseTopicListResponse(resp, page);
    if (!parsed.ok || parsed.data === null) {
      return new ApiResult<TopicSummary[]>(false, null, parsed.status, parsed.errorMessage, parsed.challengeRequired, parsed.authRequired);
    }
    return new ApiResult<TopicSummary[]>(true, parsed.data.topics, parsed.status);
  }

  static async fetchUserPendingPosts(username: string): Promise<ApiResult<UserActivityRow[]>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/posts/' + encodeURIComponent(username) + '/pending.json',
      'GET'
    );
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
    const raw: Object[] = asArray(root['pending_posts']);
    const items: UserActivityRow[] = [];
    for (let i = 0; i < raw.length; i++) {
      const rec: Record<string, Object> | null = asRecord(raw[i]);
      if (rec === null) {
        continue;
      }
      const row: UserActivityRow = new UserActivityRow();
      row.topicId = readNum(rec, 'topic_id', 0);
      row.title = stripHtmlToPlainText(readNonEmptyStr(rec, 'title', readNonEmptyStr(rec, 'topic_title', '待审核内容')));
      row.excerpt = stripHtmlToPlainText(readNonEmptyStr(rec, 'raw_text', readNonEmptyStr(rec, 'raw', '')));
      row.categoryId = readNum(rec, 'category_id', 0);
      row.createdAtIso = readStr(rec, 'created_at', '');
      row.username = username;
      items.push(row);
    }
    return new ApiResult<UserActivityRow[]>(true, items, resp.status);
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
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async deletePostBoost(boostId: number): Promise<ApiResult<boolean>> {
    if (boostId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效的助力记录');
    }
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/discourse-boosts/boosts/' + boostId.toString() + '.json',
      'DELETE'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async toggleAcceptAnswer(postId: number, accept: boolean): Promise<ApiResult<boolean>> {
    if (postId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效楼层');
    }
    const endpoint: string = accept ? '/solution/accept.json' : '/solution/unaccept.json';
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + endpoint,
      'POST',
      headers,
      'id=' + encodeURIComponent(postId.toString())
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, accept, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async saveBookmarkWithReminder(
    postId: number,
    name: string = '',
    reminderAtIso: string = '',
    existingBookmarkId: number = 0
  ): Promise<ApiResult<number>> {
    if (postId <= 0) {
      return new ApiResult<number>(false, null, 0, '无效楼层');
    }
    const parts: string[] = [
      'bookmarkable_id=' + encodeURIComponent(postId.toString()),
      'bookmarkable_type=Post',
      'auto_delete_preference=0'
    ];
    if (name.trim().length > 0) {
      parts.push('name=' + encodeURIComponent(name.trim()));
    }
    if (reminderAtIso.trim().length > 0) {
      parts.push('reminder_at=' + encodeURIComponent(reminderAtIso.trim()));
    }
    const isUpdate: boolean = existingBookmarkId > 0;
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
      return new ApiResult<number>(true, id, resp.status);
    }
    return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async flagPost(postId: number, flagTypeId: number = 4, message: string = ''): Promise<ApiResult<boolean>> {
    const parts: string[] = [
      'id=' + encodeURIComponent(postId.toString()),
      'post_action_type_id=' + encodeURIComponent(flagTypeId.toString()),
      'flag_topic=false'
    ];
    if (message.trim().length > 0) {
      parts.push('message=' + encodeURIComponent(message.trim()));
    }
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/post_actions.json',
      'POST',
      headers,
      parts.join('&')
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async requestUserDataExport(): Promise<ApiResult<boolean>> {
    const headers: Map<string, string> = new Map<string, string>();
    headers.set('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/export_csv/export_entity.json',
      'POST',
      headers,
      'entity=user_archive'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async fetchCloudDrafts(): Promise<ApiResult<CloudDraftItem[]>> {
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/drafts.json',
      'GET'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<CloudDraftItem[]>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 403) {
      return new ApiResult<CloudDraftItem[]>(false, null, resp.status, '请先登录后查看云端草稿', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<CloudDraftItem[]>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (root === null) {
      return new ApiResult<CloudDraftItem[]>(false, null, resp.status, '响应格式异常，请稍后重试');
    }
    const arr: Object[] = asArray(root['drafts']);
    const out: CloudDraftItem[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec: Record<string, Object> | null = asRecord(arr[i]);
      if (rec === null) {
        continue;
      }
      const key: string = readStr(rec, 'draft_key', '').trim();
      if (key.length === 0) {
        continue;
      }
      let dataObj: Record<string, Object> | null = asRecord(rec['data']);
      if (dataObj === null && typeof rec['data'] === 'string') {
        dataObj = DiscourseClient.parseJsonObject(rec['data'] as string);
      }
      const item: CloudDraftItem = new CloudDraftItem();
      item.draftKey = key;
      item.sequence = readNum(rec, 'sequence', 0);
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
      if (item.raw.trim().length > 0 || item.title.trim().length > 0 || item.recipients.trim().length > 0) {
        out.push(item);
      }
    }
    return new ApiResult<CloudDraftItem[]>(true, out, resp.status);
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
      return new ApiResult<number>(true, readNum(root, 'draft_sequence', sequence + 1), resp.status);
    }
    return new ApiResult<number>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async deleteCloudDraft(draftKey: string, sequence: number): Promise<ApiResult<boolean>> {
    const encodedKey: string = encodeURIComponent(draftKey);
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/drafts/' + encodedKey + '.json?sequence=' + encodeURIComponent(sequence.toString()),
      'DELETE'
    );
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<boolean>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status >= 200 && resp.status < 300) {
      // Discourse 在 sequence 过期时也会返回 200 但未真正删除，二次查询确认并在冲突时按最新 sequence 重试一次
      const verifyResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
        DiscourseClient.BASE_URL + '/drafts/' + encodedKey + '.json',
        'GET'
      );
      if (verifyResp.status >= 200 && verifyResp.status < 300) {
        const vRoot: Record<string, Object> | null = DiscourseClient.parseJsonObject(verifyResp.body);
        const existingDraft: Object | undefined = vRoot !== null ? vRoot['draft'] : undefined;
        const stillExists: boolean = existingDraft !== null && existingDraft !== undefined &&
          (typeof existingDraft !== 'string' || (existingDraft as string).trim().length > 0);
        if (stillExists) {
          const latestSeq: number = readNum(vRoot, 'draft_sequence', sequence + 1);
          const retryResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
            DiscourseClient.BASE_URL + '/drafts/' + encodedKey + '.json?sequence=' + encodeURIComponent(latestSeq.toString()),
            'DELETE'
          );
          if (retryResp.isCloudflareChallenge()) {
            return new ApiResult<boolean>(false, null, retryResp.status, '需要完成站点安全验证', true, false);
          }
          if (retryResp.status < 200 || retryResp.status >= 300) {
            return new ApiResult<boolean>(false, null, retryResp.status, DiscourseClient.extractErrorMessage(retryResp));
          }
        }
      }
      return new ApiResult<boolean>(true, true, resp.status);
    }
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async updateUserProfileInfo(
    username: string,
    name: string,
    bioRaw: string,
    location: string,
    website: string
  ): Promise<ApiResult<boolean>> {
    const parts: string[] = [
      'name=' + encodeURIComponent(name.trim()),
      'bio_raw=' + encodeURIComponent(bioRaw.trim()),
      'location=' + encodeURIComponent(location.trim()),
      'website=' + encodeURIComponent(website.trim())
    ];
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/u/' + encodeURIComponent(username) + '.json',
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
    return new ApiResult<boolean>(false, null, resp.status, DiscourseClient.extractErrorMessage(resp));
  }

  static async fetchDirectChatUnread(userId: number): Promise<boolean> {
    if (userId <= 0) {
      return false;
    }
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Discourse-Background', 'true');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/chat/api/me/channels',
      'GET',
      hdrs,
      '',
      true
    );
    if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
      return false;
    }
    const root: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    return DirectChatUnread.parseDirectChatUnread(root, userId);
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

  static async fetchSiteEmojis(): Promise<boolean> {
    if (LinuxDoEmojiCatalog.hasSyncedServerEmojis()) {
      return true;
    }
    const hdrs: Map<string, string> = new Map<string, string>();
    hdrs.set('Discourse-Background', 'true');
    const resp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      DiscourseClient.BASE_URL + '/emojis.json',
      'GET',
      hdrs,
      '',
      true
    );
    if (resp.status < 200 || resp.status >= 300 || resp.isCloudflareChallenge()) {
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
        return true;
      }
    } catch (_) {
    }
    return false;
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
      return new ApiResult<string>(true, QrLoginCodec.encodePayload(apiKey, otp, cleanUser, 0), 200);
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
    const prevAuthCookie: string = ArkWebApiBridge.shared().getAuthCookiePair();
    const expectedUser: string = expectedUsername.trim().toLowerCase();
    const otpUrl: string = DiscourseClient.BASE_URL + '/session/otp/' + encodeURIComponent(cleanOtp);
    const otpHeaders: Map<string, string> = new Map<string, string>();
    otpHeaders.set('Accept', 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8');
    const otpResp: BridgeHttpResponse = await ArkWebApiBridge.shared().executeHttp(
      otpUrl,
      'POST',
      otpHeaders,
      '',
      false,
      DiscourseClient.BASE_URL + '/'
    );
    DiagnosticLogger.info(
      'AUTH',
      'OtpExchange',
      'OTP POST result status=' + otpResp.status.toString() + ' src=' + otpResp.responseSource + ' diag=' + otpResp.body.slice(0, 120)
    );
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
    if (otpResp.status < 200 || otpResp.status >= 400 || DiscourseClient.isOtpRejectedByServerBody(otpResp.body)) {
      return new ApiResult<CurrentUserProfile>(
        false,
        null,
        otpResp.status,
        '登录口令已失效或被拒绝，请重新授权'
      );
    }

    const userRes: ApiResult<CurrentUserProfile> = await DiscourseClient.fetchCurrentUser();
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
      if (prevAuthCookie.length > 0 && expectedUser.length === 0 && nextAuthCookie === prevAuthCookie) {
        return new ApiResult<CurrentUserProfile>(false, null, 409, '登录口令未更新会话，请重新授权后再试');
      }
      DiagnosticLogger.info('AUTH', 'OtpExchange', 'Redeemed OTP session for @' + userRes.data.username);
      const cleanApiKey: string = apiKey.trim();
      if (cleanApiKey.length > 0) {
        const revokeHeaders: Map<string, string> = new Map<string, string>();
        revokeHeaders.set('User-Api-Key', cleanApiKey);
        ArkWebApiBridge.shared().executeHttp(
          DiscourseClient.BASE_URL + '/user-api-key/revoke.json',
          'POST',
          revokeHeaders,
          '',
          true
        );
      }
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

  private static extractErrorMessage(resp: BridgeHttpResponse): string {
    const parsed: Record<string, Object> | null = DiscourseClient.parseJsonObject(resp.body);
    if (parsed !== null) {
      const errs: Object[] = asArray(parsed['errors']);
      if (errs.length > 0 && typeof errs[0] === 'string') {
        return errs[0] as string;
      }
      const single: string = readStr(parsed, 'error', '');
      if (single.length > 0) {
        return single;
      }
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
    profile.trustLevel = readNum(rec, 'trust_level', 0);
    profile.title = readStr(rec, 'title', '');
    profile.flairUrl = readStr(rec, 'flair_url', '');
    profile.primaryGroupName = readStr(rec, 'primary_group_name', '');
    profile.admin = readBool(rec, 'admin', false);
    profile.moderator = readBool(rec, 'moderator', false);
    profile.canInviteToForum = readBool(rec, 'can_invite_to_forum', false);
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
    u.trustLevel = readNum(rec, 'trust_level', 1);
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

  private static mapTopicSummary(rec: Record<string, Object>, usersMap: Map<number, TopicUser>): TopicSummary {
    const t: TopicSummary = new TopicSummary();
    t.id = readNum(rec, 'id', 0);
    t.title = DiscourseClient.resolveCleanTopicTitle(rec);
    t.slug = readStr(rec, 'slug', '');
    t.postsCount = readNum(rec, 'posts_count', 1);
    t.highestPostNumber = Math.max(readNum(rec, 'highest_post_number', t.postsCount), t.postsCount);
    t.lastReadPostNumber = readNum(rec, 'last_read_post_number', 0);
    t.replyCount = readNum(rec, 'reply_count', Math.max(0, t.postsCount - 1));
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
    if (originalPoster !== null) {
      t.originalPoster = originalPoster;
    } else if (firstPoster !== null) {
      t.originalPoster = firstPoster;
    } else {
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
    p.primaryGroupName = readStr(rec, 'primary_group_name', '');
    p.flairUrl = readStr(rec, 'flair_url', '');
    p.userTitle = readStr(rec, 'user_title', '');
    p.trustLevel = readNum(rec, 'trust_level', 1);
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
    p.canEdit = readBool(rec, 'can_edit', readBool(rec, 'yours', false));
    p.canDelete = readBool(rec, 'can_delete', false);
    p.deletedAtIso = readStr(rec, 'deleted_at', '');
    p.canBoost = readBool(rec, 'can_boost', false);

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
    for (let i = 0; i < actions.length; i++) {
      const act: Record<string, Object> | null = asRecord(actions[i]);
      if (act !== null && readNum(act, 'id', 0) === 2) {
        p.likeCount = readNum(act, 'count', 0);
        p.likedByMe = readBool(act, 'acted', false);
        break;
      }
    }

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
