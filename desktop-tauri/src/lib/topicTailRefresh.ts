import type { PostItemModel, TopicDetailModel } from "./types";

export interface TailRefreshMergeOptions {
  onlyOpFilter: boolean;
  filterUsername?: string | null;
}

export interface TailRefreshMergeResult {
  detail: TopicDetailModel;
  addedCount: number;
}

/**
 * 原地增量合并尾部新评论：
 * - 绝不替换现有楼层引用（保留 1 楼徽章与渲染态，避免整页闪刷和滚动跳位）
 * - 合并去重 `streamIds`，同步抬高 `postsCount` / `replyCount`
 * - `onlyOpFilter` 模式下仅计入与追加楼主新回复
 */
export function mergeIncrementalTailPosts(
  prevDetail: TopicDetailModel,
  incomingStreamTailIds: readonly number[],
  fetchedPosts: readonly PostItemModel[],
  options: TailRefreshMergeOptions
): TailRefreshMergeResult {
  const opPost = prevDetail.posts.find((p) => p.postNumber === 1);
  const opUserId = opPost?.userId;
  const opUsername = opPost?.username?.toLowerCase();
  const explicitFilterUser = options.filterUsername?.trim().toLowerCase() || "";
  const isUserFiltered = Boolean(explicitFilterUser) || options.onlyOpFilter;

  const previousStreamIds = new Set(prevDetail.streamIds);
  const existingStreamSet = new Set(previousStreamIds);
  const mergedStreamIds = [...prevDetail.streamIds];
  if (!isUserFiltered) {
    for (const id of incomingStreamTailIds) {
      if (id > 0 && !existingStreamSet.has(id)) {
        existingStreamSet.add(id);
        mergedStreamIds.push(id);
      }
    }
  }

  const existingPostIds = new Set(prevDetail.posts.map((p) => p.id));
  const eligibleNew: PostItemModel[] = [];
  for (const post of fetchedPosts) {
    if (existingPostIds.has(post.id)) continue;
    if (explicitFilterUser) {
      if (post.username.toLowerCase() !== explicitFilterUser) continue;
    } else if (options.onlyOpFilter) {
      const isOp =
        (opUserId != null && post.userId != null && post.userId === opUserId) ||
        (!!opUsername && post.username.toLowerCase() === opUsername);
      if (!isOp) continue;
    }
    existingPostIds.add(post.id);
    if (!existingStreamSet.has(post.id)) {
      existingStreamSet.add(post.id);
      mergedStreamIds.push(post.id);
    }
    eligibleNew.push(post);
  }

  if (eligibleNew.length === 0) {
    const updatedStreamOnly =
      mergedStreamIds.length > prevDetail.streamIds.length
        ? {
            ...prevDetail,
            streamIds: mergedStreamIds,
            postsCount: Math.max(prevDetail.postsCount, mergedStreamIds.length),
          }
        : prevDetail;
    return {
      detail: updatedStreamOnly,
      addedCount: 0,
    };
  }

  const mergedPosts = [...prevDetail.posts, ...eligibleNew].sort(
    (a, b) => a.postNumber - b.postNumber
  );
  const highestPostNumber = mergedPosts.reduce(
    (max, p) => Math.max(max, p.postNumber),
    prevDetail.highestPostNumber ?? 1
  );
  // A partial stream may omit older IDs. Count only confirmed arrivals beyond its previous high-water mark.
  const previousHighest = prevDetail.highestPostNumber;
  const newTailCount = previousHighest == null ? 0 : eligibleNew.filter(
    post => post.postNumber > previousHighest && !previousStreamIds.has(post.id)
  ).length;
  const nextPostsCount = Math.max(prevDetail.postsCount + newTailCount, mergedStreamIds.length);

  return {
    detail: {
      ...prevDetail,
      streamIds: mergedStreamIds,
      posts: mergedPosts,
      postsCount: nextPostsCount,
      highestPostNumber,
    },
    addedCount: eligibleNew.length,
  };
}

// A sparse stream can have far fewer entries than its highest floor number.
export function liveTailFloor(detail: TopicDetailModel): number {
  const last = detail.posts.at(-1);
  if (!last) return 0;
  if (detail.highestPostNumber) return Math.max(last.postNumber, detail.highestPostNumber);
  return detail.streamIds.length >= detail.postsCount && last.id === detail.streamIds.at(-1)
    ? last.postNumber : 0;
}

export function newLiveReplies(detail: TopicDetailModel, posts: PostItemModel[], afterFloor: number): PostItemModel[] {
  if (!posts.length) return [];
  const known = new Set(detail.streamIds);
  for (const post of detail.posts) known.add(post.id);
  return posts.filter(post => {
    if (post.topicId !== detail.id || post.postNumber <= afterFloor || known.has(post.id)) return false;
    known.add(post.id);
    return true;
  });
}

export function mergeLiveReplies(detail: TopicDetailModel, posts: PostItemModel[]): TopicDetailModel {
  const previousTail = liveTailFloor(detail);
  const fresh = newLiveReplies(detail, posts, previousTail);
  if (!fresh.length) return detail;
  const ids = fresh.map(p => p.id);
  // Keep the current pagination window contiguous when the reader is in earlier replies.
  if (detail.posts.at(-1)?.postNumber !== previousTail) {
    return {
      ...detail,
      streamIds: detail.streamIds.length >= detail.postsCount ? [...detail.streamIds, ...ids] : detail.streamIds,
      postsCount: Math.max(detail.postsCount, detail.streamIds.length) + ids.length,
      highestPostNumber: Math.max(previousTail, ...fresh.map(p => p.postNumber)),
    };
  }
  return mergeIncrementalTailPosts(detail, ids, fresh, { onlyOpFilter: false }).detail;
}
