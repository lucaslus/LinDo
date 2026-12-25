// @contract
// Owned state:    none (pure DTO mappers, error classifiers & protocol helper functions)
// Inputs/Events:  mapDiscourse*, mapCurrentUser, mapCategory, parseCurrentUser, isPreSendLocalAbort, extractErrorMessage, parseTagNames, normalizeTagList
// Forbidden:      UI imports, SessionStore, mutable caches
// Log tag:        [harmony.discourse.mappers]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import {
  asArray,
  asRecord,
  CategoryMeta,
  CloudDraftItem,
  CurrentUserProfile,
  GrantedBadgeItem,
  PollModel,
  PollOptionModel,
  PostBoostChip,
  PostItem,
  PostReactionChip,
  parseCookedSegments,
  readBool,
  readNonEmptyStr,
  readNum,
  readPositiveNum,
  readStr,
  stripHtmlToPlainText,
  TopicSummary,
  TopicUser
} from '../../model/LinuxDoModels';
import { ArkWebApiBridge } from '../ArkWebApiBridge';
import { BridgeHttpResponse, WebBridgeContract } from '../WebBridgeContract';
import { DiscourseCallResult } from '../LindoDiscourseClient';
import { ApiResult } from './DiscourseClientModels';

export class DiscourseMappers {
  static readonly BASE_URL: string = 'https://linux.do';

  static parseJsonObject(raw: string): Record<string, Object> | null {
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

  static extractErrorMessage(resp: BridgeHttpResponse): string {
    if (resp.isPausedChallengeRead) {
      return '站点正在限流检查，请稍后重试或去验证';
    }
    const parsed: Record<string, Object> | null = DiscourseMappers.parseJsonObject(resp.body);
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

  static isUnauthenticated403(resp: BridgeHttpResponse): boolean {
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

  static isWriteSessionLost(resp: BridgeHttpResponse): boolean {
    if (resp.isCloudflareChallenge()) {
      return false;
    }
    return resp.status === 401 ||
      resp.loggedOutHeader.toLowerCase() === 'true' ||
      DiscourseMappers.isUnauthenticated403(resp);
  }

  static writeFailureResult<T>(resp: BridgeHttpResponse, fallbackMessage: string = ''): ApiResult<T> {
    if (DiscourseMappers.isWriteSessionLost(resp)) {
      return new ApiResult<T>(false, null, resp.status > 0 ? resp.status : 401, '登录状态已失效，请重新登录', false, true);
    }
    const msg: string = fallbackMessage.length > 0 ? fallbackMessage : DiscourseMappers.extractErrorMessage(resp);
    return new ApiResult<T>(false, null, resp.status, msg, false, false);
  }

  static isPreSendLocalAbort(resp: BridgeHttpResponse): boolean {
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

  static discourseFailureToApiResult<T>(res: DiscourseCallResult, fallbackMsg: string = '请求失败，请稍后重试'): ApiResult<T> {
    const msg: string = res.errorMessageZh.trim().length > 0 ? res.errorMessageZh.trim() : fallbackMsg;
    return new ApiResult<T>(false, null, res.status, msg, res.isChallenge, res.isUnauthenticated);
  }

  static resolveCleanTopicTitle(rec: Record<string, Object> | null): string {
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

  static parseCurrentUser(resp: BridgeHttpResponse): ApiResult<CurrentUserProfile> {
    if (resp.isCloudflareChallenge()) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '需要完成站点安全验证', true, false);
    }
    if (resp.status === 401 || resp.status === 404 || resp.loggedOutHeader.toLowerCase() === 'true') {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '当前未登录', false, true);
    }
    if (resp.status < 200 || resp.status >= 300) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, DiscourseMappers.extractErrorMessage(resp));
    }
    const root: Record<string, Object> | null = DiscourseMappers.parseJsonObject(resp.body);
    if (root === null || root['current_user'] === undefined) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '暂时无法确认登录状态');
    }
    const userRec: Record<string, Object> | null = asRecord(root !== null ? root['current_user'] : null);
    if (userRec === null) {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    const profile: CurrentUserProfile = DiscourseMappers.mapCurrentUser(userRec);
    if (profile.id <= 0 || profile.username.length === 0 || profile.username.trim().toLowerCase() === 'linuxdo_user') {
      return new ApiResult<CurrentUserProfile>(false, null, resp.status, '未登录会话', false, true);
    }
    return new ApiResult<CurrentUserProfile>(true, profile, resp.status);
  }

  static mapCurrentUser(rec: Record<string, Object>): CurrentUserProfile {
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

  static mapCategory(rec: Record<string, Object>): CategoryMeta {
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

  static mapDiscourseCategory(rec: Record<string, Object>, categoryCache: Map<number, CategoryMeta>): CategoryMeta {
    const c: CategoryMeta = new CategoryMeta();
    c.id = readNum(rec, 'id', 0);
    c.name = readStr(rec, 'name', '');
    c.slug = readStr(rec, 'slug', '');
    c.colorHex = readNonEmptyStr(rec, 'colorHex', '0088CC');
    c.description = readStr(rec, 'description', '');
    c.topicTemplate = readStr(rec, 'topicTemplate', '');
    c.topicCount = readNum(rec, 'topicCount', 0);
    c.parentCategoryId = readNum(rec, 'parentCategoryId', 0);
    c.readRestricted = readBool(rec, 'readRestricted', false);
    const subs: Object[] = asArray(rec['subcategories']);
    for (let j = 0; j < subs.length; j++) {
      const subRec: Record<string, Object> | null = asRecord(subs[j]);
      if (subRec !== null) {
        const subMeta: CategoryMeta = DiscourseMappers.mapDiscourseCategory(subRec, categoryCache);
        if (subMeta.id > 0) {
          subMeta.parentCategoryId = c.id;
          categoryCache.set(subMeta.id, subMeta);
          c.subcategories.push(subMeta);
        }
      }
    }
    return c;
  }

  static mapDiscourseBadge(rec: Record<string, Object>): GrantedBadgeItem | null {
    const bid: number = readNum(rec, 'id', 0);
    if (bid <= 0) {
      return null;
    }
    const gb: GrantedBadgeItem = new GrantedBadgeItem();
    gb.id = bid;
    gb.name = readStr(rec, 'name', '');
    gb.description = readStr(rec, 'description', '');
    gb.longDescription = readStr(rec, 'longDescription', '');
    gb.badgeTypeId = readNum(rec, 'badgeTypeId', 3);
    gb.badgeGroupingId = readNum(rec, 'badgeGroupingId', 0);
    gb.badgeGroupingName = readStr(rec, 'badgeGroupingName', '');
    // LD-198: Keep personal earned `count` separate from site-wide `grantCount`.
    gb.earnedCount = readPositiveNum(rec, 'count', 1);
    gb.grantCount = readNum(rec, 'grantCount', 0);
    gb.allowTitle = readBool(rec, 'allowTitle', false);
    gb.granted = readBool(rec, 'isEarned', false);
    gb.userBadgeId = readNum(rec, 'userBadgeId', 0);
    gb.grantedAtIso = readStr(rec, 'grantedAt', '');
    gb.imageUrl = readStr(rec, 'imageUrl', '');
    gb.iconName = readStr(rec, 'icon', '');
    return gb;
  }

  static mapDiscoursePoll(pr: Record<string, Object>): PollModel {
    const m: PollModel = new PollModel();
    m.name = readStr(pr, 'name', 'poll');
    m.pollType = readStr(pr, 'pollType', 'regular') === 'multiple' ? 'multiple' : 'regular';
    m.status = readStr(pr, 'status', 'open');
    m.voters = readNum(pr, 'voters', 0);
    m.resultsMode = readStr(pr, 'resultsMode', 'always');
    const mvArr: Object[] = asArray(pr['myVotes']);
    for (let j = 0; j < mvArr.length; j++) {
      const s: string = String(mvArr[j]).trim();
      if (s.length > 0) {
        m.myVotes.push(s);
      }
    }
    const rawOpts: Object[] = asArray(pr['options']);
    for (let j = 0; j < rawOpts.length; j++) {
      const oRec: Record<string, Object> | null = asRecord(rawOpts[j]);
      if (oRec === null) {
        continue;
      }
      const oid: string = readStr(oRec, 'id', '').trim();
      if (oid.length > 0) {
        m.options.push(new PollOptionModel(oid, readStr(oRec, 'text', ''), readNum(oRec, 'votes', 0)));
      }
    }
    return m;
  }

  static mapDiscoursePostItem(rec: Record<string, Object>): PostItem {
    const p: PostItem = new PostItem();
    p.id = readNum(rec, 'id', 0);
    p.topicId = readNum(rec, 'topicId', 0);
    p.postNumber = readNum(rec, 'postNumber', 1);
    p.userId = readNum(rec, 'userId', 0);
    p.username = readStr(rec, 'username', '');
    const dName: string = readStr(rec, 'displayUsername', '').trim();
    p.displayName = dName.length > 0 ? dName : p.username;
    p.avatarTemplate = readStr(rec, 'avatarTemplate', '');
    p.animatedAvatar = readStr(rec, 'animatedAvatar', '');
    p.primaryGroupName = readStr(rec, 'primaryGroupName', '');
    p.flairUrl = readStr(rec, 'flairUrl', '');
    p.userTitle = readStr(rec, 'userTitle', '');
    const tlVal: Object | undefined = rec['trustLevel'];
    p.trustLevel = typeof tlVal === 'number' && Number.isFinite(tlVal) ? tlVal : -1;
    p.moderator = readBool(rec, 'moderator', false);
    p.admin = readBool(rec, 'admin', false);
    p.version = readNum(rec, 'version', 1);
    p.postType = readNum(rec, 'postType', 1);
    p.actionCode = readStr(rec, 'actionCode', '');
    p.createdAtIso = readStr(rec, 'createdAt', '');
    p.cookedHtml = readStr(rec, 'cooked', '');
    p.segments = parseCookedSegments(p.cookedHtml);
    p.replyToPostNumber = readNum(rec, 'replyToPostNumber', 0);
    const replyUserRec: Record<string, Object> | null = asRecord(rec['replyToUser']);
    p.replyToUsername = readStr(replyUserRec, 'username', '');
    p.replyToAvatarTemplate = readStr(replyUserRec, 'avatarTemplate', '');
    p.replyCount = readNum(rec, 'replyCount', 0);
    p.isAcceptedAnswer = readBool(rec, 'acceptedAnswer', false);
    p.canAcceptAnswer = readBool(rec, 'canAcceptAnswer', false) || readBool(rec, 'canUnacceptAnswer', false);
    p.bookmarked = readBool(rec, 'bookmarked', false);
    p.bookmarkId = readNum(rec, 'bookmarkId', 0);
    p.bookmarkName = readStr(rec, 'bookmarkName', '');
    p.bookmarkReminderAtIso = readStr(rec, 'bookmarkReminderAt', '');
    p.isRead = readBool(rec, 'rawRead', false);
    p.canViewEditHistory = readBool(rec, 'canViewEditHistory', false);
    p.editReason = readStr(rec, 'editReason', '');
    p.yours = readBool(rec, 'yours', false);
    const rawCanEditVal: Object | undefined = rec['rawCanEdit'];
    p.canEdit = typeof rawCanEditVal === 'boolean' ? rawCanEditVal : p.yours;
    p.canDelete = readBool(rec, 'canDelete', false);
    p.deletedAtIso = readStr(rec, 'deletedAt', '');
    p.canBoost = readBool(rec, 'canBoost', false);
    p.userSignature = readStr(rec, 'userSignature', '').trim();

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
      let rawBoost: string = readStr(bRec, 'raw', '').trim();
      chip.cookedHtml = cookedBoost.length > 0 ? cookedBoost : rawBoost;
      if (rawBoost.length === 0 && cookedBoost.length > 0) {
        rawBoost = cookedBoost
          .replace(/<img\b[^>]*?(?:title|alt)="([^"]+)"[^>]*>/gi, '$1')
          .replace(/<[^>]+>/g, '')
          .trim();
      }
      chip.raw = rawBoost;
      const bUser: Record<string, Object> | null = asRecord(bRec['user']);
      chip.userId = readPositiveNum(bUser, 'id', 0);
      chip.username = readStr(bUser, 'username', '');
      chip.displayName = readStr(bUser, 'name', '');
      chip.avatarTemplate = readStr(bUser, 'avatarTemplate', '');
      chip.createdAtIso = readStr(bRec, 'createdAt', '');
      chip.canDelete = readBool(bRec, 'canDelete', false);
      if (chip.raw.length > 0 || chip.cookedHtml.length > 0) {
        p.boosts.push(chip);
      }
    }

    const seenBadges: Set<number> = new Set<number>();
    const rawAuthorBadges: Object[] = asArray(rec['authorBadges']);
    for (let i = 0; i < rawAuthorBadges.length; i++) {
      const bRec: Record<string, Object> | null = asRecord(rawAuthorBadges[i]);
      if (bRec !== null) {
        const gb: GrantedBadgeItem | null = DiscourseMappers.mapDiscourseBadge(bRec);
        if (gb !== null && !seenBadges.has(gb.id)) {
          seenBadges.add(gb.id);
          p.authorBadges.push(gb);
        }
      }
    }
    const rawGrantedBadges: Object[] = asArray(rec['badgesGranted']);
    for (let i = 0; i < rawGrantedBadges.length; i++) {
      const bRec: Record<string, Object> | null = asRecord(rawGrantedBadges[i]);
      if (bRec !== null) {
        const gb: GrantedBadgeItem | null = DiscourseMappers.mapDiscourseBadge(bRec);
        if (gb !== null && !seenBadges.has(gb.id)) {
          seenBadges.add(gb.id);
          p.authorBadges.push(gb);
        }
      }
    }

    p.likeCount = readNum(rec, 'actionsLikeCount', readNum(rec, 'likeCount', 0));
    p.likedByMe = readBool(rec, 'likedByMe', false);
    const serverCanLikeVal: Object | undefined = rec['serverCanLike'];
    p.canLike = p.yours ? false : (typeof serverCanLikeVal === 'boolean' ? serverCanLikeVal : true);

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
    const curReactId: string = readStr(rec, 'currentUserReactionId', '');
    if (curReactId.length > 0) {
      p.myReactionId = curReactId;
      if (curReactId === 'heart') {
        p.likedByMe = true;
      }
    }

    const rawPolls: Object[] = asArray(rec['polls']);
    for (let i = 0; i < rawPolls.length; i++) {
      const pr: Record<string, Object> | null = asRecord(rawPolls[i]);
      if (pr !== null) {
        p.polls.push(DiscourseMappers.mapDiscoursePoll(pr));
      }
    }
    return p;
  }

  static mapDiscourseTopicUser(rec: Record<string, Object> | null): TopicUser {
    const u: TopicUser = new TopicUser();
    if (rec === null) {
      return u;
    }
    u.id = readNum(rec, 'id', readNum(rec, 'userId', 0));
    u.username = readStr(rec, 'username', '');
    u.name = readNonEmptyStr(rec, 'name', readNonEmptyStr(rec, 'displayName', u.username));
    u.avatarTemplate = readNonEmptyStr(rec, 'avatarTemplate', readStr(rec, 'avatar_template', ''));
    u.animatedAvatar = readNonEmptyStr(rec, 'animatedAvatar', readStr(rec, 'animated_avatar', ''));
    u.primaryGroupName = readNonEmptyStr(rec, 'primaryGroupName', readStr(rec, 'primary_group_name', ''));
    const flairObj: Record<string, Object> | null = asRecord(rec['flair']);
    u.flairUrl = readNonEmptyStr(rec, 'flairUrl', readStr(flairObj, 'url', ''));
    u.trustLevel = readNum(rec, 'trustLevel', -1);
    u.admin = readBool(rec, 'admin', false);
    u.moderator = readBool(rec, 'moderator', false);
    return u;
  }

  static mapDiscourseTopicSummary(
    rec: Record<string, Object>,
    categoryCache: Map<number, CategoryMeta>,
    privateMessages: boolean = false,
    viewerLower: string = ''
  ): TopicSummary {
    const t: TopicSummary = new TopicSummary();
    t.id = readNum(rec, 'id', 0);
    t.title = readStr(rec, 'title', '');
    t.fancyTitle = readStr(rec, 'fancyTitle', '');
    t.slug = readStr(rec, 'slug', '');
    t.postsCount = readNum(rec, 'postsCount', 1);
    t.highestPostNumber = Math.max(readNum(rec, 'highestPostNumber', t.postsCount), t.postsCount);
    t.lastReadPostNumber = readNum(rec, 'lastReadPostNumber', 0);
    t.replyCount = Math.max(0, t.postsCount - 1, readNum(rec, 'replyCount', 0));
    t.views = readNum(rec, 'views', 0);
    t.likeCount = readNum(rec, 'likeCount', 0);
    t.categoryId = readNum(rec, 'categoryId', 0);
    t.archetype = readStr(rec, 'archetype', '');
    const cachedCat: CategoryMeta | undefined = categoryCache.get(t.categoryId);
    if (cachedCat !== undefined) {
      t.categoryName = cachedCat.name;
      t.categoryColorHex = cachedCat.colorHex;
    } else {
      t.categoryName = readStr(rec, 'categoryName', '');
      t.categoryColorHex = readStr(rec, 'categoryColorHex', '');
    }
    if ((privateMessages || t.archetype === 'private_message') && t.categoryName.length === 0) {
      t.categoryName = '私信';
      t.categoryColorHex = '0EA5E9';
    }
    t.excerpt = readStr(rec, 'excerpt', '');
    t.pinned = readBool(rec, 'pinned', false);
    t.closed = readBool(rec, 'closed', false);
    t.archived = readBool(rec, 'archived', false);
    t.unseen = readBool(rec, 'unseen', false);
    t.unreadPosts = Math.max(0, readNum(rec, 'unreadPosts', 0));
    t.hasAcceptedAnswer = readBool(rec, 'hasAcceptedAnswer', false);
    t.bookmarked = readBool(rec, 'bookmarked', false);
    t.createdAtIso = readNonEmptyStr(rec, 'createdAtIso', readStr(rec, 'createdAt', ''));
    t.lastPostedAtIso = readNonEmptyStr(rec, 'lastPostedAtIso', readNonEmptyStr(rec, 'lastPostedAt', t.createdAtIso));
    t.tags = DiscourseMappers.parseTagNames(rec['tags']);
    const opRec: Record<string, Object> | null = asRecord(rec['originalPoster']);
    const opUser: TopicUser | null = opRec !== null ? DiscourseMappers.mapDiscourseTopicUser(opRec) : null;
    if (privateMessages || t.archetype === 'private_message') {
      const participants: Object[] = asArray(rec['participantAvatars']);
      let counterparty: TopicUser | null = null;
      let firstParticipant: TopicUser | null = null;
      for (let i = 0; i < participants.length; i++) {
        const pRec: Record<string, Object> | null = asRecord(participants[i]);
        if (pRec === null) {
          continue;
        }
        const u: TopicUser = DiscourseMappers.mapDiscourseTopicUser(pRec);
        if (u.username.trim().length === 0) {
          continue;
        }
        if (firstParticipant === null) {
          firstParticipant = u;
        }
        if (viewerLower.length > 0 && u.username.trim().toLowerCase() !== viewerLower && counterparty === null) {
          counterparty = u;
        }
      }
      const pmPoster: TopicUser | null = counterparty ?? opUser ?? firstParticipant;
      if (pmPoster !== null) {
        t.originalPoster = pmPoster;
      }
    } else if (opUser !== null) {
      t.originalPoster = opUser;
    }
    return t;
  }

  static mapDiscourseCloudDraft(rec: Record<string, Object>): CloudDraftItem | null {
    const key: string = readStr(rec, 'draftKey', '').trim();
    if (key.length === 0) {
      return null;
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
    item.tags = DiscourseMappers.parseTagNames(rec['tags']);
    return item;
  }

  static parseTagNames(raw: Object | null | undefined): string[] {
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

  static normalizeTagList(tags: string[]): string[] {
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

  static extractQueryParam(urlStr: string, key: string): string {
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

  static isOtpRejectedByServerBody(body: string): boolean {
    const lower: string = body.toLowerCase();
    return lower.includes('missing, invalid or expired token') ||
      lower.includes('incorrect_otp') ||
      lower.includes('invalid_token') ||
      lower.includes('token has expired') ||
      lower.includes('expired token') ||
      lower.includes('not_found') ||
      (lower.includes('id="login-form"') && lower.includes('login-account-name'));
  }

  static resolveUploadTargetUrl(rawTarget: string): string {
    const t: string = rawTarget.trim();
    if (t.length === 0) {
      return '';
    }
    if (t.startsWith('//')) {
      return 'https:' + t;
    }
    if (t.startsWith('/')) {
      return DiscourseMappers.BASE_URL + t;
    }
    if (/^http:\/\/(?:www\.)?linux\.do\//i.test(t)) {
      return t.replace(/^http:\/\//i, 'https://');
    }
    return t;
  }
}
