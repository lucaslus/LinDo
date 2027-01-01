package do_.linux.lindo

import do_.linux.lindo.core.copy.ReaderFontScalePreset
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicTailRefresh
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.site.ReadingHistorySearch
import do_.linux.lindo.ui.AppAppearance
import do_.linux.lindo.ui.components.LinDoTokens
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TypographyAndTailRefreshTest {

    private fun samplePost(id: Int, postNumber: Int, username: String = "u$postNumber", userId: Int = postNumber) = PostItemModel(
        id = id,
        topicId = 500,
        postNumber = postNumber,
        userId = userId,
        username = username,
        displayName = username,
        avatarTemplate = "/a.png",
        cookedHtml = "<p>post $postNumber</p>",
        createdAtText = "1m",
        trustLevel = 2,
        likeCount = 0,
        likedByMe = false,
        bookmarkedByMe = false,
        replyCount = 0
    )

    private fun sampleTopic(
        id: Int,
        title: String,
        category: String = "开发调优",
        author: String = "alice",
        tags: List<String> = emptyList()
    ) = TopicSummary(
        id = id,
        title = title,
        slug = "t-$id",
        postsCount = 5,
        replyCount = 4,
        views = 100,
        likeCount = 3,
        categoryId = 4,
        categoryName = category,
        tags = tags,
        lastPostedAt = "1m",
        originalPoster = TopicUser(
            id = 1,
            username = author,
            name = author,
            avatarTemplate = "/a.png"
        )
    )

    @Test
    fun t1_unifiedFiveStepTypographyScaleAndNonInvertedBaselines() {
        assertEquals(listOf(0.88f, 0.94f, 1.0f, 1.12f, 1.28f), AppAppearance.fontScales)
        assertEquals(ReaderFontScalePreset.STANDARD, ReaderFontScalePreset.fromScale(1.0f))
        assertEquals(ReaderFontScalePreset.MAXIMUM, ReaderFontScalePreset.fromScale(1.30f))
        // Headline & compact feed title must not invert below reading body!
        assertTrue(LinDoTokens.Headline.value > LinDoTokens.Body.value, "Loose feed headline should exceed body")
        assertTrue(LinDoTokens.CompactHeadline.value >= 15.5f, "Compact feed headline must be >= 15.5sp")
    }

    @Test
    fun t2_readingHistoryMultiTokenFilterAndCloudInSeenQuery() {
        val local = listOf(
            sampleTopic(3211140, "antigravity缓存大调查", "开发调优", "丁真珍珠", listOf("AI")),
            sampleTopic(3211101, "请教Codex子Agent并发上限", "开发调优", "QyQj", listOf("Codex"))
        )
        val cloud = listOf(
            sampleTopic(3211101, "请教Codex子Agent并发上限", "开发调优", "QyQj"),
            sampleTopic(2999001, "三个月前的 Codex MCP 实战笔记", "开发调优", "olddev")
        )

        val merged = ReadingHistorySearch.filterAndMerge(local, cloud, "codex")
        assertEquals(listOf(3211101, 2999001), merged.map { it.topic.id })
        assertEquals(false, merged[0].fromCloudSearch)
        assertEquals(true, merged[1].fromCloudSearch)

        val byId = ReadingHistorySearch.filterAndMerge(local, emptyList(), "#3211140")
        assertEquals(listOf(3211140), byId.map { it.topic.id })

        assertNull(ReadingHistorySearch.buildSeenQuery("   "))
        assertEquals("codex 并发 in:seen", ReadingHistorySearch.buildSeenQuery("codex  并发"))
        assertEquals("codex in:seen", ReadingHistorySearch.buildSeenQuery("codex in:seen"))
    }

    @Test
    fun t3_incrementalTopicTailRefreshAppendsOnlyNewPostsAndRespectsOnlyOp() {
        val base = TopicDetailModel(
            id = 500,
            title = "测试",
            categoryName = "开发调优",
            postsCount = 2,
            views = 10,
            likeCount = 1,
            streamIds = listOf(10, 11),
            posts = listOf(samplePost(10, 1, "op_user", userId = 1), samplePost(11, 2, "other", userId = 2)),
            originalPosterUsername = "op_user"
        )
        assertEquals(listOf(12, 13), TopicTailRefresh.extractNewTailIds(base.posts, listOf(11, 12, 13, 12)))

        val incoming = listOf(samplePost(12, 3, "alice", userId = 3), samplePost(13, 23689, "op_user", userId = 1))
        val mergedAll = TopicTailRefresh.merge(base, listOf(12, 13), incoming, onlyOpFilter = false)
        assertEquals(2, mergedAll.addedCount)
        assertEquals(23689, mergedAll.detail.highestPostNumber)
        assertEquals(listOf(1, 2, 3, 23689), mergedAll.detail.posts.map { it.postNumber })
        assertEquals(listOf(10, 11, 12, 13), mergedAll.detail.streamIds)
        assertEquals(4, mergedAll.detail.postsCount)
        val partial = base.copy(postsCount = 3873, highestPostNumber = 23688)
        assertEquals(3874, TopicTailRefresh.merge(partial, listOf(13), incoming.takeLast(1), onlyOpFilter = false).detail.postsCount)

        val mergedOpOnly = TopicTailRefresh.merge(base, listOf(12, 13), incoming, onlyOpFilter = true)
        assertEquals(1, mergedOpOnly.addedCount)
        assertEquals(listOf(1, 2, 23689), mergedOpOnly.detail.posts.map { it.postNumber })
        assertEquals(listOf(10, 11, 13), mergedOpOnly.detail.streamIds)

        val mergedOnlyMe = TopicTailRefresh.merge(
            base,
            listOf(12, 13),
            incoming,
            onlyOpFilter = false,
            filterUsername = "ALICE"
        )
        assertEquals(1, mergedOnlyMe.addedCount)
        assertEquals(listOf(10, 11, 12), mergedOnlyMe.detail.streamIds)
        assertEquals(listOf(1, 2, 3), mergedOnlyMe.detail.posts.map { it.postNumber })
    }

    @Test
    fun liveRepliesPreserveEarlierWindowAndIgnoreOtherTopicsAndDuplicateArrivals() {
        val first = samplePost(10, 1)
        val newPost = samplePost(12, 23005)
        val detail = TopicDetailModel(id = 500, title = "长帖", categoryName = "讨论",
            posts = listOf(first), streamIds = listOf(10, 11), highestPostNumber = 23000, postsCount = 3873)
        val page = listOf(first, newPost, newPost, newPost.copy(id = 13, topicId = 501))
        val arrivals = TopicTailRefresh.newLiveReplies(detail, page, TopicTailRefresh.liveTailFloor(detail))
        assertEquals(listOf(newPost), arrivals)
        val merged = TopicTailRefresh.mergeLiveReplies(detail, arrivals)
        assertTrue(merged.posts === detail.posts)
        assertTrue(merged.streamIds === detail.streamIds)
        val fullStream = detail.copy(postsCount = 2)
        assertEquals(listOf(10, 11, 12), TopicTailRefresh.mergeLiveReplies(fullStream, arrivals).streamIds)
        assertEquals(3874, merged.postsCount)
        assertEquals(23005, merged.highestPostNumber)
        assertTrue(TopicTailRefresh.mergeLiveReplies(merged, arrivals) === merged)

        val atEnd = detail.copy(posts = listOf(first, samplePost(11, 23000)))
        assertEquals(listOf(1, 23000, 23005), TopicTailRefresh.mergeLiveReplies(atEnd, arrivals).posts.map { it.postNumber })
        assertEquals(0, TopicTailRefresh.liveTailFloor(detail.copy(highestPostNumber = null, streamIds = listOf(10))))
    }
}
