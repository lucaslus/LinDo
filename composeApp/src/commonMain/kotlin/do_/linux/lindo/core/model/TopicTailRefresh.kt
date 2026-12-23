package do_.linux.lindo.core.model

data class TopicTailMergeResult(
    val detail: TopicDetailModel,
    val addedCount: Int
)

/**
 * 帖子底部原地增量尾刷新合并器：只追加尚未加载的新楼层，绝不重建已有楼层或跳动滚动条。
 */
object TopicTailRefresh {
    fun liveTailFloor(detail: TopicDetailModel): Int {
        val last = detail.posts.lastOrNull() ?: return 0
        detail.highestPostNumber?.let { return maxOf(last.postNumber, it) }
        return if (detail.streamIds.size >= detail.postsCount && detail.streamIds.lastOrNull() == last.id) last.postNumber else 0
    }

    fun newLiveReplies(detail: TopicDetailModel, posts: List<PostItemModel>, afterFloor: Int): List<PostItemModel> {
        if (posts.isEmpty()) return emptyList()
        val known = detail.streamIds.toHashSet()
        detail.posts.forEach { known.add(it.id) }
        return posts.filter { it.topicId == detail.id && it.postNumber > afterFloor && known.add(it.id) }
    }

    fun mergeLiveReplies(detail: TopicDetailModel, posts: List<PostItemModel>): TopicDetailModel {
        val previousTail = liveTailFloor(detail)
        val fresh = newLiveReplies(detail, posts, previousTail)
        if (fresh.isEmpty()) return detail
        val ids = fresh.map { it.id }
        if (detail.posts.lastOrNull()?.postNumber != previousTail) {
            // Only extend a complete ID stream. Extending a partial one would skip intervening replies on "load more".
            return detail.copy(
                streamIds = if (detail.streamIds.size >= detail.postsCount) detail.streamIds + ids else detail.streamIds,
                postsCount = maxOf(detail.postsCount, detail.streamIds.size) + ids.size,
                highestPostNumber = maxOf(previousTail, fresh.maxOf { it.postNumber })
            )
        }
        return merge(detail, ids, fresh, onlyOpFilter = false).detail
    }

    fun extractNewTailIds(
        loadedPosts: List<PostItemModel>,
        candidatePostIds: List<Int>,
        batchLimit: Int = 20
    ): List<Int> {
        if (do_.linux.lindo.core.NativeLindoCoreBridge.loaded) {
            return do_.linux.lindo.core.network.LindoDiscourseClient.extractNewTailIds(
                loadedPostIds = loadedPosts.map { it.id },
                candidatePostIds = candidatePostIds,
                batchLimit = batchLimit
            )
        }
        val loadedIds = loadedPosts.mapTo(HashSet()) { it.id }
        val out = ArrayList<Int>()
        val seen = HashSet<Int>()
        for (id in candidatePostIds) {
            if (id <= 0 || id in loadedIds || !seen.add(id)) continue
            out.add(id)
            if (out.size >= batchLimit) break
        }
        return out
    }

    fun merge(
        prevDetail: TopicDetailModel,
        incomingStreamTailIds: List<Int>,
        fetchedPosts: List<PostItemModel>,
        onlyOpFilter: Boolean
    ): TopicTailMergeResult {
        val opPost = prevDetail.posts.firstOrNull { it.postNumber == 1 }
        val opUserId = opPost?.userId?.takeIf { it > 0 }
        val opUsername = (prevDetail.originalPosterUsername ?: opPost?.username)?.lowercase()

        val previousStreamIds = prevDetail.streamIds.toHashSet()
        val streamSet = LinkedHashSet<Int>(prevDetail.streamIds)
        for (id in incomingStreamTailIds) {
            if (id > 0) streamSet.add(id)
        }

        val existingPostIds = prevDetail.posts.mapTo(HashSet()) { it.id }
        val eligibleNew = ArrayList<PostItemModel>()
        for (post in fetchedPosts) {
            if (post.id in existingPostIds) continue
            if (onlyOpFilter) {
                val isOp = (opUserId != null && post.userId > 0 && post.userId == opUserId) ||
                    (!opUsername.isNullOrBlank() && post.username.equals(opUsername, ignoreCase = true))
                if (!isOp) continue
            }
            existingPostIds.add(post.id)
            streamSet.add(post.id)
            eligibleNew.add(post)
        }

        val mergedStreamIds = streamSet.toList()
        if (eligibleNew.isEmpty()) {
            val streamUpdated = if (mergedStreamIds.size > prevDetail.streamIds.size) {
                prevDetail.copy(
                    streamIds = mergedStreamIds,
                    postsCount = maxOf(prevDetail.postsCount, mergedStreamIds.size)
                )
            } else {
                prevDetail
            }
            return TopicTailMergeResult(detail = streamUpdated, addedCount = 0)
        }

        val mergedPosts = (prevDetail.posts + eligibleNew).sortedBy { it.postNumber }
        val highestFloor = mergedPosts.maxOfOrNull { it.postNumber } ?: prevDetail.postsCount
        val newTailCount = prevDetail.highestPostNumber?.let { highest ->
            eligibleNew.count { it.postNumber > highest && it.id !in previousStreamIds }
        } ?: 0
        val nextPostsCount = maxOf(prevDetail.postsCount + newTailCount, mergedStreamIds.size)
        val nextHighest = maxOf(prevDetail.highestPostNumber ?: 0, highestFloor)

        return TopicTailMergeResult(
            detail = prevDetail.copy(
                streamIds = mergedStreamIds,
                posts = mergedPosts,
                postsCount = nextPostsCount,
                highestPostNumber = nextHighest
            ),
            addedCount = eligibleNew.size
        )
    }
}
