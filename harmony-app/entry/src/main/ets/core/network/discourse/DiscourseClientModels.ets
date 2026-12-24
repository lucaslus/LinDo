// @contract
// Owned state:    none (pure Discourse client DTOs, query builder, and bounded TTL cache class)
// Inputs/Events:  ApiResult, FeedPageResult, NotificationPageResult, GlobalSearchBundle, UploadMediaResult, TagChoices, buildCustomRangeTopSearchQuery
// Forbidden:      network calls or ArkWeb dependencies
// Log tag:        [harmony.discourse.models]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

import {
  CategoryMeta,
  CloudDraftItem,
  FeedSortKey,
  NotificationItem,
  SearchHitItem,
  SearchTagItem,
  TopicSummary,
  TopicUser,
  TopPeriodKey
} from '../../model/LinuxDoModels';
import { LindoCoreSyncDispatcher } from '../LindoCoreBridge';
import { LindoDiscourseClient } from '../LindoDiscourseClient';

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

export class CustomRangeTopCacheEntry {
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

export class SearchEntry<T> {
  value: T;
  expires: number;

  constructor(value: T, ttl: number) {
    this.value = value;
    this.expires = Date.now() + ttl;
  }
}

export class SearchCache<T> {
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

