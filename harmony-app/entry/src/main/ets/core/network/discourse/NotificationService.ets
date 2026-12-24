// @contract
// Owned state:    none (stateless notification fetch/read service)
// Inputs/Events:  normalizeLoadMoreUrl, fetchPage, markRead, markAllRead
// Forbidden:      UI imports, DiscourseClient direct import
// Log tag:        [harmony.discourse.notifications]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { asArray, asRecord, NotificationItem, readBool, readNum, readStr } from '../../model/LinuxDoModels';
import { DiscourseCallResult } from '../LindoDiscourseClient';
import { AvatarCache } from './AvatarCache';
import { ApiResult, NotificationPageResult } from './DiscourseClientModels';
import { DiscourseMappers } from './DiscourseMappers';

export class NotificationService {
  static normalizeLoadMoreUrl(raw: string): string {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return '';
    }
    let pathAndQuery: string = trimmed;
    if (trimmed.startsWith('https://linux.do/')) {
      pathAndQuery = trimmed.slice('https://linux.do'.length);
    } else if (trimmed.startsWith('http://linux.do/')) {
      pathAndQuery = trimmed.slice('http://linux.do'.length);
    }
    if (!pathAndQuery.startsWith('/notifications')) {
      return '';
    }
    const qIdx: number = pathAndQuery.indexOf('?');
    const pathPart: string = qIdx >= 0 ? pathAndQuery.slice(0, qIdx) : pathAndQuery;
    const queryPart: string = qIdx >= 0 ? pathAndQuery.slice(qIdx) : '';
    const jsonPath: string = pathPart.endsWith('.json') ? pathPart : (pathPart + '.json');
    return jsonPath + queryPart;
  }

  static async fetchPage(
    nextPageUrl: string,
    isBackground: boolean,
    callDiscourse: (op: string, params: Record<string, Object>) => Promise<DiscourseCallResult>
  ): Promise<ApiResult<NotificationPageResult>> {
    const cleanNext: string = nextPageUrl.trim();
    let normalizedNext: string = '';
    if (cleanNext.length > 0) {
      normalizedNext = NotificationService.normalizeLoadMoreUrl(cleanNext);
      if (normalizedNext.length === 0) {
        return new ApiResult<NotificationPageResult>(true, new NotificationPageResult(), 200);
      }
    }
    const params: Record<string, Object> = {};
    params['background'] = isBackground;
    if (normalizedNext.length > 0) {
      params['nextPageUrl'] = normalizedNext;
    }
    const res: DiscourseCallResult = await callDiscourse('fetch_notifications_page', params);
    if (!res.ok) {
      if (res.isChallenge) {
        return new ApiResult<NotificationPageResult>(false, null, res.status, '需要完成站点安全验证', true, false);
      }
      if (res.status === 401 || res.status === 403) {
        return new ApiResult<NotificationPageResult>(false, null, res.status, '登录后查看消息通知', false, true);
      }
      return DiscourseMappers.discourseFailureToApiResult<NotificationPageResult>(res, '加载消息通知失败');
    }
    const root: Record<string, Object> | null = asRecord(res.data);
    if (root === null) {
      return new ApiResult<NotificationPageResult>(false, null, res.status, '响应格式异常，请稍后重试');
    }
    const warmups: Object[] = asArray(root['avatarWarmups']);
    for (let i = 0; i < warmups.length; i++) {
      const w: Record<string, Object> | null = asRecord(warmups[i]);
      const u: string = readStr(w, 'username', '').trim();
      const tpl: string = readStr(w, 'avatarTemplate', '').trim();
      if (u.length > 0 && tpl.length > 0) {
        AvatarCache.cache(u, tpl);
      }
    }
    const pageOut: NotificationPageResult = new NotificationPageResult();
    const rawItems: Object[] = asArray(root['items']);
    for (let i = 0; i < rawItems.length; i++) {
      const nRec: Record<string, Object> | null = asRecord(rawItems[i]);
      if (nRec === null) {
        continue;
      }
      const id: number = readNum(nRec, 'id', 0);
      if (id <= 0) {
        continue;
      }
      const item: NotificationItem = new NotificationItem();
      item.id = id;
      item.notificationType = readNum(nRec, 'notificationType', 0);
      item.read = readBool(nRec, 'read', true);
      item.createdAtIso = readStr(nRec, 'createdAt', '');
      item.topicId = readNum(nRec, 'topicId', 0);
      item.postNumber = readNum(nRec, 'postNumber', 1);
      item.slug = readStr(nRec, 'slug', '');
      const cnt: number = readNum(nRec, 'count', 0);
      item.count = cnt > 0 ? cnt : 1;
      item.badgeId = readNum(nRec, 'badgeId', 0);
      item.badgeName = readStr(nRec, 'badgeName', '');
      item.chatChannelId = readNum(nRec, 'chatChannelId', 0);
      item.chatMessageId = readNum(nRec, 'chatMessageId', 0);
      item.reactionIcon = readStr(nRec, 'reactionIcon', '');
      item.actorUsername = readStr(nRec, 'actorUsername', '');
      const primaryActor: string = readStr(nRec, 'primaryActor', '');
      const rawTpl: string = readStr(nRec, 'actorAvatarTemplate', '').trim();
      const resolvedTpl: string = rawTpl.length > 0
        ? rawTpl
        : (primaryActor.length > 0 ? AvatarCache.get(primaryActor) : '');
      item.actingAvatarTemplate = resolvedTpl;
      if (primaryActor.length > 0 && resolvedTpl.length > 0) {
        AvatarCache.cache(primaryActor, resolvedTpl);
      }
      item.groupName = readStr(nRec, 'groupName', '');
      item.customActionLabel = readStr(nRec, 'customActionLabel', '');
      item.fancyTitle = readStr(nRec, 'title', '');
      const excerpt: string = readStr(nRec, 'excerpt', '');
      item.displayExcerpt = excerpt.length > 0 ? excerpt : item.fancyTitle;
      pageOut.items.push(item);
    }
    pageOut.nextPageUrl = readStr(root, 'nextPageUrl', '');
    return new ApiResult<NotificationPageResult>(true, pageOut, res.status);
  }

  static async markRead(
    notificationId: number,
    isBackground: boolean,
    callDiscourse: (op: string, params: Record<string, Object>) => Promise<DiscourseCallResult>
  ): Promise<ApiResult<boolean>> {
    if (notificationId <= 0) {
      return new ApiResult<boolean>(false, null, 0, '无效通知');
    }
    const params: Record<string, Object> = {};
    params['notificationId'] = notificationId;
    params['background'] = isBackground;
    const res: DiscourseCallResult = await callDiscourse('mark_notifications_read', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseMappers.discourseFailureToApiResult<boolean>(res, '标记通知已读失败');
  }

  static async markAllRead(
    callDiscourse: (op: string, params: Record<string, Object>) => Promise<DiscourseCallResult>
  ): Promise<ApiResult<boolean>> {
    const params: Record<string, Object> = {};
    params['background'] = false;
    const res: DiscourseCallResult = await callDiscourse('mark_notifications_read', params);
    if (res.ok) {
      return new ApiResult<boolean>(true, true, res.status);
    }
    return DiscourseMappers.discourseFailureToApiResult<boolean>(res, '标记全部已读失败');
  }
}
