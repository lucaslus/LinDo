// @contract
// Owned state:    topicBookmarkIdCache (bounded LRU), singlePostByFloorCache (bounded LRU)
// Inputs/Events:  get/put/removeByBookmarkId, getCachedSinglePostByNumber/putSinglePostCache, clear
// Forbidden:      network calls, UI imports, SessionStore
// Log tag:        [harmony.cache.bookmark]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { PostItem } from '../../model/LinuxDoModels';

export class TopicBookmarkIdCache {
  private static readonly MAX_TOPIC_BOOKMARK_CACHE: number = 300;
  private static readonly MAX_SINGLE_POST_CACHE: number = 500;

  private static topicBookmarkIdCache: Map<number, number> = new Map<number, number>();
  private static singlePostByFloorCache: Map<string, PostItem> = new Map<string, PostItem>();

  static get(topicId: number): number {
    return TopicBookmarkIdCache.topicBookmarkIdCache.get(topicId) ?? 0;
  }

  static put(topicId: number, bookmarkId: number): void {
    if (topicId <= 0 || bookmarkId <= 0) {
      return;
    }
    if (TopicBookmarkIdCache.topicBookmarkIdCache.has(topicId)) {
      TopicBookmarkIdCache.topicBookmarkIdCache.delete(topicId);
    } else if (TopicBookmarkIdCache.topicBookmarkIdCache.size >= TopicBookmarkIdCache.MAX_TOPIC_BOOKMARK_CACHE) {
      const oldest: number | undefined = TopicBookmarkIdCache.topicBookmarkIdCache.keys().next().value;
      if (oldest !== undefined) {
        TopicBookmarkIdCache.topicBookmarkIdCache.delete(oldest);
      }
    }
    TopicBookmarkIdCache.topicBookmarkIdCache.set(topicId, bookmarkId);
  }

  static removeTopic(topicId: number): void {
    TopicBookmarkIdCache.topicBookmarkIdCache.delete(topicId);
  }

  static removeByBookmarkId(bookmarkId: number): void {
    if (bookmarkId <= 0) {
      return;
    }
    const keysToDelete: number[] = [];
    TopicBookmarkIdCache.topicBookmarkIdCache.forEach((val: number, key: number) => {
      if (val === bookmarkId) {
        keysToDelete.push(key);
      }
    });
    for (let i = 0; i < keysToDelete.length; i++) {
      TopicBookmarkIdCache.topicBookmarkIdCache.delete(keysToDelete[i]);
    }
  }

  static putSinglePost(topicId: number, post: PostItem): void {
    if (topicId <= 0 || post.postNumber <= 0) {
      return;
    }
    const key: string = topicId.toString() + ':' + post.postNumber.toString();
    if (TopicBookmarkIdCache.singlePostByFloorCache.has(key)) {
      TopicBookmarkIdCache.singlePostByFloorCache.delete(key);
    } else if (TopicBookmarkIdCache.singlePostByFloorCache.size >= TopicBookmarkIdCache.MAX_SINGLE_POST_CACHE) {
      const oldest: string | undefined = TopicBookmarkIdCache.singlePostByFloorCache.keys().next().value;
      if (oldest !== undefined) {
        TopicBookmarkIdCache.singlePostByFloorCache.delete(oldest);
      }
    }
    TopicBookmarkIdCache.singlePostByFloorCache.set(key, post);
  }

  static getSinglePost(topicId: number, postNumber: number): PostItem | null {
    if (topicId <= 0 || postNumber <= 0) {
      return null;
    }
    return TopicBookmarkIdCache.singlePostByFloorCache.get(topicId.toString() + ':' + postNumber.toString()) ?? null;
  }

  static clear(): void {
    TopicBookmarkIdCache.topicBookmarkIdCache.clear();
    TopicBookmarkIdCache.singlePostByFloorCache.clear();
  }
}
