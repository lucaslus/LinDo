// @contract
// Owned state:    CachedTopicDetailEntry, CachedHotTopicsEntry constants & types
// Inputs/Events:  TOPIC_DETAIL_CACHE_TTL_MS, TOPIC_DETAIL_CACHE_MAX, HOT_TOPICS_CACHE_TTL_MS, FEED_REQUEST_TIMEOUT_MS
// Forbidden:      ArkUI components, SessionStore
// Log tag:        [harmony.ui.topic_cache]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { TopicDetail, TopicSummary } from '../model/LinuxDoModels';

export const TOPIC_DETAIL_CACHE_TTL_MS: number = 90_000;
export const TOPIC_DETAIL_CACHE_MAX: number = 28;
export const HOT_TOPICS_CACHE_TTL_MS: number = 300_000;
export const FEED_REQUEST_TIMEOUT_MS: number = 34_000;

export class CachedTopicDetailEntry {
  detail: TopicDetail;
  cachedAtMs: number;

  constructor(detail: TopicDetail, cachedAtMs: number) {
    this.detail = detail;
    this.cachedAtMs = cachedAtMs;
  }
}

export class CachedHotTopicsEntry {
  topics: TopicSummary[];
  cachedAtMs: number;

  constructor(topics: TopicSummary[], cachedAtMs: number) {
    this.topics = topics;
    this.cachedAtMs = cachedAtMs;
  }
}
