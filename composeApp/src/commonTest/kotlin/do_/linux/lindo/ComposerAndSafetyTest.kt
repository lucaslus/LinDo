package do_.linux.lindo

import do_.linux.lindo.core.cf.*
import do_.linux.lindo.core.session.*
import do_.linux.lindo.core.compose.*
import do_.linux.lindo.core.model.*
import do_.linux.lindo.core.network.*
import do_.linux.lindo.core.render.*
import kotlinx.coroutines.*
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.*
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.KeyFactory
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import java.util.UUID
import javax.crypto.Cipher
import kotlin.test.*

class ComposerAndSafetyTest {
    private fun owner() = "test-${UUID.randomUUID()}"
    private suspend fun withTransport(handler: suspend (String, String, Map<String, String>?) -> Pair<Int, String>?, block: suspend () -> Unit) {
        val previous = UserApiKeyAuthManager.webViewHttpExecutor
        val prevRequireBrowserOnly = UserApiKeyAuthManager.requireBrowserTransportOnly
        try {
            UserApiKeyAuthManager.requireBrowserTransportOnly = true
            NetworkPolicyEngine.resetForTesting()
            UserApiKeyAuthManager.webViewHttpExecutor = { url, method, form, _ -> handler(url, method, form) }
            block()
        } finally {
            UserApiKeyAuthManager.webViewHttpExecutor = previous
            UserApiKeyAuthManager.requireBrowserTransportOnly = prevRequireBrowserOnly
            LinuxDoRepository.clearChallengeCooldown()
            LinuxDoRepository.clearTransientRateLimit()
        }
    }

    @AfterTest
    fun tearDown() {
        LinuxDoRepository.clearUserSessionCaches()
        LinuxDoRepository.clearChallengeCooldown()
        LinuxDoRepository.clearTransientRateLimit()
    }

    @Test fun searchDistinguishesOfflineFromAValidEmptyResult() = runTest {
        withTransport({ _, _, _ -> null }) {
            val error = assertFailsWith<ApiReadException> { LinuxDoRepository.searchCommunity("lindo") }
            assertEquals(ApiFailureKind.Connection, error.kind)
        }
        withTransport({ url, _, _ ->
            if (url.contains("/search.json")) 200 to """{"posts":[],"topics":[]}""" else null
        }) {
            assertTrue(LinuxDoRepository.searchCommunity("lindo").isEmpty())
        }
    }

    @Test fun composerTagChoicesUseWebFiltersAndHandleASmallerSiteLimit() = runTest {
        val requests = mutableListOf<String>()
        withTransport({ url, method, _ ->
            assertEquals("GET", method)
            requests.add(URLDecoder.decode(url, "UTF-8"))
            if (!url.endsWith("&limit=5")) 400 to """{"errors":["limit is required"]}"""
            else 200 to """
                {"results":[{"id":42,"name":"快问快答","count":1280},
                {"id":43,"name":"仅限其他版块","disabled":true,"title":"这个版块不能使用此标签"}],
                "required_tag_group":{"name":"讨论类型"}}
            """.trimIndent()
        }) {
            val choices = LinuxDoRepository.fetchCategoryAllowedTags(4, "问答", mapOf("已经选中" to 7))
            assertEquals(2, requests.size)
            assertTrue(requests.all { it.contains("categoryId=4") && it.contains("filterForInput=true") })
            assertTrue(requests.all { it.contains("selected_tag_ids[]=7") })
            assertTrue(requests.last().contains("limit=5"))
            assertEquals("快问快答", choices.options.first().name)
            assertEquals(1280, choices.options.first().count)
            assertTrue(choices.options.last().disabled)
            assertEquals("讨论类型", choices.requiredGroup)
        }
    }

    @Test fun rawEditingRequiresTheActualSourceAndKeepsItsTopic() = runTest {
        withTransport({ _, _, _ -> 200 to """{"id":88,"topic_id":11,"post_number":3,"username":"writer","raw":"**source**","cooked":"<p><strong>source</strong></p>"}""" }) {
            val post = LinuxDoRepository.fetchPostForEditing(88)
            assertEquals("**source**", post.raw)
            assertEquals(11, post.topicId)
        }
        withTransport({ _, _, _ -> 200 to """{"id":88,"topic_id":11,"post_number":3,"username":"writer","cooked":"<p>source</p>"}""" }) {
            assertFailsWith<ApiMutationException> { LinuxDoRepository.fetchPostForEditing(88) }
        }
    }

    @Test fun draftRestorationPreservesActionAndPostIdentity() = runTest {
        val data = buildJsonObject { put("reply", "edited source"); put("action", "edit"); put("postId", 88); put("topicId", 11) }.toString()
        val response = buildJsonObject { put("drafts", buildJsonArray { add(buildJsonObject {
            put("draft_key", "edit_post_88"); put("sequence", 7); put("data", data)
        }) }) }.toString()
        withTransport({ _, _, _ -> 200 to response }) {
            val draft = LinuxDoRepository.fetchCloudDrafts().single()
            assertEquals("edit", draft.action); assertEquals(88, draft.postId); assertEquals(11, draft.topicId); assertEquals(7, draft.sequence)
            assertNull(draft.replyToPostNumber)
        }
    }

    @Test fun localDraftsRecoverImmediatelyAndAreAccountScoped() {
        val alice = owner(); val bob = owner()
        val draft = ComposerDraft(alice, "topic_1", ComposerAction.REPLY, raw = "not yet synced", topicId = 1)
        LocalComposerDrafts.save(draft)
        assertEquals(draft.raw, LocalComposerDrafts.get(alice, "topic_1")?.raw)
        assertNull(LocalComposerDrafts.get(bob, "topic_1"))
        LocalComposerDrafts.remove(alice, "topic_1")
        assertNull(LocalComposerDrafts.get(alice, "topic_1"))
    }

    @Test fun cloudDraftUsesTheRealSequenceAndValidJson() = runTest {
        val account = owner()
        val draft = ComposerDraft(account, "new_topic", ComposerAction.NEW_TOPIC, raw = "before\tafter\n\"quote\"", title = "draft title", tags = listOf("tag"))
        val session = ComposerDraftSession(draft)
        session.update(draft)
        var observedSequence: String? = null
        withTransport({ _, method, form ->
            if (method == "GET") 200 to """{"draft":null,"draft_sequence":9}"""
            else {
                observedSequence = form?.get("sequence")
                val data = Json.parseToJsonElement(form!!.getValue("data")).jsonObject
                assertEquals(draft.raw, data["reply"]?.jsonPrimitive?.content)
                assertFalse(form.getValue("data").contains('\t'), "Wire JSON must escape literal tab characters")
                200 to """{"draft_sequence":10}"""
            }
        }) { assertTrue(session.sync()) }
        assertEquals("9", observedSequence); assertEquals(10, session.savedSequence); assertTrue(session.isSynced())
    }

    @Test fun publicationWaitsForDraftWriteAndNeverRecreatesIt() = runTest {
        val started = CompletableDeferred<Unit>(); val release = CompletableDeferred<Unit>()
        val draft = ComposerDraft(owner(), "new_topic", ComposerAction.NEW_TOPIC, raw = "body text", title = "draft title", sequence = 4)
        val session = ComposerDraftSession(draft); session.update(draft)
        val events = mutableListOf<String>()
        withTransport({ _, method, _ -> when (method) {
            "POST" -> { events += "save"; started.complete(Unit); release.await(); 200 to """{"draft_sequence":5}""" }
            "DELETE" -> { events += "delete"; 200 to """{"success":true}""" }
            else -> 200 to """{"draft":null,"draft_sequence":5}"""
        } }) {
            val saving = async { session.sync() }; started.await()
            val publishing = async { session.publish { events += "publish"; 101 } }
            assertEquals(listOf("save"), events)
            release.complete(Unit); assertTrue(saving.await()); assertEquals(101, publishing.await())
            assertTrue(session.sync())
            assertEquals(listOf("save", "publish", "delete"), events)
            assertNull(LocalComposerDrafts.get(draft.owner, draft.key))
        }
    }

    @Test fun clearingAReplyWaitsForItsPendingSaveAndReopensEmpty() = runTest {
        val account = owner()
        val empty = ComposerDraft(account, "topic_8", ComposerAction.REPLY, topicId = 8, title = "原话题标题")
        val session = ComposerDraftSession(empty)
        val writing = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        var serverRaw: String? = null
        var version = 2
        val deletes = mutableListOf<String>()
        withTransport({ url, method, _ -> when (method) {
            "POST" -> {
                writing.complete(Unit); release.await()
                serverRaw = "已经删除的正文"
                version++
                200 to """{"draft_sequence":$version}"""
            }
            "DELETE" -> {
                deletes += url.substringAfter("sequence=")
                if (deletes.last() == version.toString()) serverRaw = null
                200 to """{"success":true}"""
            }
            else -> 200 to buildJsonObject {
                put("draft_sequence", version)
                put("draft", serverRaw?.let { buildJsonObject { put("reply", it) } } ?: JsonNull)
            }.toString()
        } }) {
            session.prepareWithRemote()
            session.update(empty.copy(raw = "已经删除的正文"))
            val saving = async { session.sync() }
            writing.await()
            session.update(empty.copy(raw = " \n"))
            assertNull(LocalComposerDrafts.get(account, empty.key))
            val closing = async(start = CoroutineStart.UNDISPATCHED) { session.closeClearedDraft() }
            assertFalse(closing.isCompleted)
            release.complete(Unit)
            saving.await()
            closing.await()
            assertEquals(listOf("3"), deletes)
            assertNull(LocalComposerDrafts.get(account, empty.key))
            val reopened = ComposerDraftSession(empty)
            assertNull(reopened.prepareWithRemote())
            assertTrue(reopened.current.raw.isBlank())
        }
    }

    @Test fun clearingReplyLeavesAnotherFloorsCloudDraftAlone() = runTest {
        val empty = ComposerDraft(owner(), "topic_8", ComposerAction.REPLY, topicId = 8, replyToPostNumber = 2)
        val session = ComposerDraftSession(empty)
        withTransport({ _, method, _ ->
            assertEquals("GET", method)
            200 to """{"draft_sequence":4,"draft":{"reply":"另一楼的草稿","replyToPostNumber":3}}"""
        }) {
            assertNotNull(session.prepareWithRemote())
            session.update(empty.copy(raw = "这一楼的回复"))
            session.update(empty)
            session.closeClearedDraft()
            assertNull(LocalComposerDrafts.get(empty.owner, empty.key))
        }
    }

    @Test fun clearingRestoredDraftRechecksItsContentsWhenTheOpeningLookupWasOffline() = runTest {
        val draft = ComposerDraft(owner(), "new_topic", ComposerAction.NEW_TOPIC, raw = "上次的草稿", title = "旧标题")
        LocalComposerDrafts.save(draft)
        val session = ComposerDraftSession(draft)
        withTransport({ _, _, _ -> null }) {
            session.prepareWithRemote()
            session.update(draft.copy(raw = "", title = "保留的标题"))
            assertEquals("保留的标题", LocalComposerDrafts.get(draft.owner, draft.key)?.title)
            session.update(draft.copy(raw = "", title = ""))
            assertNull(LocalComposerDrafts.get(draft.owner, draft.key))
            assertFailsWith<ApiReadException> { session.closeClearedDraft() }
        }
        var deleted = false
        withTransport({ url, method, _ ->
            when {
                method == "DELETE" -> { assertTrue(url.endsWith("sequence=6")); deleted = true; 200 to """{"success":true}""" }
                deleted -> 200 to """{"draft":null,"draft_sequence":6}"""
                else -> 200 to """{"draft_sequence":6,"draft":{"title":"旧标题","reply":"上次的草稿"}}"""
            }
        }) { session.closeClearedDraft() }
        assertTrue(deleted)
    }

    @Test fun changingOnlyTagsMarksTheSessionUnsynced() = runTest {
        val draft = ComposerDraft(owner(), "new_topic", ComposerAction.NEW_TOPIC, raw = "body text", sequence = 1)
        val session = ComposerDraftSession(draft)
        var writtenTags = emptyList<String>()
        withTransport({ _, _, form ->
            writtenTags = Json.parseToJsonElement(form!!.getValue("data")).jsonObject["tags"]!!.jsonArray.map { it.jsonPrimitive.content }
            200 to """{"draft_sequence":2}"""
        }) {
            session.update(draft); assertTrue(session.sync()); session.update(draft.copy(tags = listOf("changed")))
            assertFalse(session.isSynced()); assertTrue(session.sync()); assertEquals(listOf("changed"), writtenTags)
        }
    }

    @Test fun deletionCannotPretendSuccessForAnOldSequence() = runTest {
        withTransport({ _, method, _ -> 200 to if (method == "DELETE") """{"success":true}""" else """{"draft":"still present","draft_sequence":12}""" }) {
            assertFalse(LinuxDoRepository.deleteCloudDraft("new_topic", 0))
        }
    }

    @Test fun discardingUnsyncedDraftSucceedsEvenWhenOffline() = runTest {
        val draft = ComposerDraft(owner(), "topic_42", ComposerAction.REPLY, raw = "offline local draft", topicId = 42)
        val session = ComposerDraftSession(draft)
        session.update(draft)
        assertNotNull(LocalComposerDrafts.get(draft.owner, draft.key))
        val previous = UserApiKeyAuthManager.webViewHttpExecutor
        try {
            UserApiKeyAuthManager.webViewHttpExecutor = { _, _, _, _ -> null }
            assertTrue(session.discard())
            assertNull(LocalComposerDrafts.get(draft.owner, draft.key))
        } finally {
            UserApiKeyAuthManager.webViewHttpExecutor = previous
        }
    }

    @Test fun detachedCloseClearedDraftReturnsImmediatelyWaitsForInFlightSaveAndDeletesCloud() = runTest {
        val account = owner()
        val empty = ComposerDraft(account, "topic_18", ComposerAction.REPLY, topicId = 18, replyToPostNumber = 2)
        val session = ComposerDraftSession(empty)
        val writing = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val deletedDone = CompletableDeferred<String>()
        var serverRaw: String? = null
        var version = 2
        withTransport({ url, method, _ -> when (method) {
            "POST" -> {
                writing.complete(Unit); release.await()
                serverRaw = "刚写完又删掉的正文"
                version++
                200 to """{"draft_sequence":$version}"""
            }
            "DELETE" -> {
                val seq = url.substringAfter("sequence=")
                if (seq == version.toString()) serverRaw = null
                deletedDone.complete(seq)
                200 to """{"success":true}"""
            }
            else -> 200 to buildJsonObject {
                put("draft_sequence", version)
                put("draft", serverRaw?.let { buildJsonObject { put("reply", it); put("replyToPostNumber", 2) } } ?: JsonNull)
            }.toString()
        } }) {
            session.prepareWithRemote()
            session.update(empty.copy(raw = "刚写完又删掉的正文"))
            val saving = async { session.sync() }
            writing.await()
            session.update(empty.copy(raw = ""))
            // Plan A: detached close returns synchronously without waiting for in-flight POST or DELETE.
            session.closeClearedDraftDetached()
            assertNull(LocalComposerDrafts.get(account, empty.key))
            release.complete(Unit)
            saving.await()
            // Finishing sync must NEVER resurrect the local draft after detached close!
            assertNull(LocalComposerDrafts.get(account, empty.key))
            val deletedSeq = withContext(Dispatchers.Default) {
                withTimeout(5_000L) { deletedDone.await() }
            }
            assertEquals("3", deletedSeq)
            assertNull(serverRaw)
        }
    }

    @Test fun detachedDiscardSuppressesStaleCloudDraftOnReopenAndLiftsOnNewerRevision() = runTest {
        val account = owner()
        val empty = ComposerDraft(account, "topic_19", ComposerAction.REPLY, topicId = 19, replyToPostNumber = 4)
        var serverRaw: String? = "已同步的旧草稿"
        var version = 5
        var failFirstDelete = true
        val retryDeleted = CompletableDeferred<Unit>()
        withTransport({ url, method, _ -> when (method) {
            "DELETE" -> {
                if (failFirstDelete) {
                    failFirstDelete = false
                    null // simulate offline failure on initial detached delete
                } else {
                    if (url.substringAfter("sequence=") == version.toString()) serverRaw = null
                    retryDeleted.complete(Unit)
                    200 to """{"success":true}"""
                }
            }
            else -> 200 to buildJsonObject {
                put("draft_sequence", version)
                put("draft", serverRaw?.let { buildJsonObject { put("reply", it); put("replyToPostNumber", 4) } } ?: JsonNull)
            }.toString()
        } }) {
            val first = ComposerDraftSession(empty)
            assertNull(first.prepareWithRemote())
            assertEquals("已同步的旧草稿", first.current.raw)
            first.discardDetached()
            assertNull(LocalComposerDrafts.get(account, empty.key))
            // Reopen while server still holds seq=5 -> tombstone suppresses resurrection and retries DELETE silently!
            val reopened = ComposerDraftSession(empty)
            assertNull(reopened.prepareWithRemote())
            assertTrue(reopened.current.raw.isBlank())
            withContext(Dispatchers.Default) {
                withTimeout(5_000L) { retryDeleted.await() }
            }
            assertNull(serverRaw)
            // If another device saves a genuinely newer revision (seq=6 > 5) after an offline discard, lift tombstone.
            LocalComposerDrafts.markCloudDiscarded(account, empty.key, knownSeq = 5, replyToPostNumber = 4)
            version = 6
            serverRaw = "另一设备的新回复"
            val newerSession = ComposerDraftSession(empty)
            assertNull(newerSession.prepareWithRemote())
            assertEquals("另一设备的新回复", newerSession.current.raw)
        }
    }

    @Test fun strictLocalContinuationAutoMergesSilentlyAndDraftsBoxHidesTombstonedCloudDraft() = runTest {
        val account = owner()
        val localDraft = ComposerDraft(
            owner = account,
            key = "topic_21",
            action = ComposerAction.REPLY,
            raw = "前缀草稿内容，我在本机继续写完了后面一段",
            topicId = 21,
            replyToPostNumber = 2
        )
        LocalComposerDrafts.save(localDraft)
        withTransport({ _, method, _ ->
            assertEquals("GET", method)
            200 to """{"draft_sequence":7,"draft":{"reply":"前缀草稿内容","replyToPostNumber":2}}"""
        }) {
            val session = ComposerDraftSession(localDraft)
            assertNull(session.prepareWithRemote(), "Strict local continuation must auto-merge without surfacing a conflict")
            assertEquals("前缀草稿内容，我在本机继续写完了后面一段", session.current.raw)
            assertEquals(7, session.savedSequence)
        }
        LocalComposerDrafts.markCloudDiscarded(account, "topic_22", knownSeq = 9, replyToPostNumber = 3)
        val merged = do_.linux.lindo.ui.mergeCloudAndLocalDraftLists(
            owner = account,
            cloud = listOf(
                do_.linux.lindo.core.discourse.CloudDraftItem(
                    draftKey = "topic_22",
                    sequence = 9,
                    title = "旧草稿",
                    excerpt = "已放弃",
                    topicId = 22,
                    replyToPostNumber = 3,
                    createdAtText = "1m",
                    raw = "已放弃"
                )
            ),
            local = emptyList()
        )
        assertTrue(merged.isEmpty(), "Tombstoned discarded cloud drafts must not flicker back in Drafts Box")
    }

    @Test fun postingKeepsIndentationAndExplainsServerRejection() = runTest {
        val raw = "    indented code\n"
        withTransport({ _, _, form -> assertEquals(raw, form?.get("raw")); 422 to """{"errors":["本版块需要一个标签"]}""" }) {
            val error = assertFailsWith<ApiMutationException> { LinuxDoRepository.createPost(11, raw) }
            assertEquals("本版块需要一个标签", error.message)
        }
    }

    @Test fun postingRecognizesNestedAndQueuedResponsesWithoutRetrying() = runTest {
        var calls = 0
        withTransport({ url, method, form ->
            assertTrue(url.endsWith("/posts.json"))
            assertEquals("POST", method)
            assertEquals("true", form?.get("nested_post"))
            when (++calls) {
                1 -> {
                    assertEquals("topic_11", form?.get("draft_key"))
                    assertEquals("3", form?.get("reply_to_post_number"))
                    200 to """{"success":true,"action":"create_post","post":{"id":77,"topic_id":11,"post_number":4,"cooked":"<p>reply</p>"}}"""
                }
                2 -> 200 to """{"id":78,"topic_id":11,"post_number":5}"""
                3 -> 200 to """{"success":true,"action":"enqueued"}"""
                else -> null
            }
        }) {
            val nested = assertIs<PostSubmission.Published<PostItemModel>>(LinuxDoRepository.createPost(11, "reply", 3, "topic_11"))
            assertEquals(4, nested.value.postNumber)
            val legacy = assertIs<PostSubmission.Published<PostItemModel>>(LinuxDoRepository.createPost(11, "legacy"))
            assertEquals(78, legacy.value.id)
            assertEquals(PostSubmission.PendingReview, LinuxDoRepository.createTopic("A topic", "text", 4))
            assertFailsWith<PostSubmissionUnconfirmed> { LinuxDoRepository.createPost(11, "uncertain") }
            assertEquals(4, calls)
        }
    }

    @Test fun unavailableTopicIsDistinctFromAnInterruptedRequest() = runTest {
        withTransport({ _, _, _ -> 410 to """{"errors":["not found"]}""" }) {
            assertTrue(LinuxDoRepository.fetchTopicDetail(42).unavailable)
        }
        withTransport({ _, _, _ -> null }) {
            assertFalse(LinuxDoRepository.fetchTopicDetail(42).unavailable)
        }
    }

    @Test fun replyPreviewUsesImageLabelAndQuotesUseOnlySelectedText() {
        val html = """<div class="lightbox-wrapper"><a class="lightbox"><img src="test.png"><div class="meta">image541×426 27.6 KB</div></a></div><p>正文</p>"""
        assertEquals("图片 正文", postPreviewText(html))
        assertEquals("图片", postPreviewText("<p>[IMG_3312]</p>"))
        assertEquals("[quote=\"author, post:3, topic:42\"]\n选中文字\n[/quote]\n\n", postQuoteMarkup("author", 3, 42, " 选中文字 "))
    }

    @Test fun formArraysDoNotTurnIntoRailsHashesOrBreakTimingKeys() {
        val pairs = formEntries(mapOf("options[0]" to "a", "options[1]" to "b", "tags[0]" to "tag", "timings[42]" to "1000"))
        assertEquals(listOf("options[]", "options[]", "tags[]", "timings[42]"), pairs.map { it.first })
    }

    @Test fun nativeVotingNeedsAConfirmedServerVote() = runTest {
        withTransport({ url, method, params ->
            assertEquals("PUT", method); assertTrue(url.endsWith("/polls/vote.json")); assertEquals("survey", params?.get("poll_name"))
            200 to """{"poll":{"name":"survey","voters":12,"options":[{"id":"option-id","votes":8}]},"vote":["option-id"]}"""
        }) {
            assertTrue(LinuxDoRepository.voteInPoll(88, "survey", listOf("option-id")))
            val snapshot = LinuxDoRepository.getPollVoteSnapshot(88, "survey")
            assertNotNull(snapshot)
            assertEquals(setOf("option-id"), snapshot.selectedIds)
            assertEquals(8, snapshot.optionVotes["option-id"])
            assertEquals(12, snapshot.voters)
        }
        withTransport({ _, _, _ -> 200 to """{"success":true}""" }) { assertFalse(LinuxDoRepository.voteInPoll(88, "survey", listOf("option-id"))) }
    }

    @Test fun middleWindowPostsAndLaterEditsMergeInReadingOrder() {
        fun post(n: Int, raw: String = "v1") = PostItemModel(n, n, 1, "writer", raw = raw)
        val merged = mergeTopicPosts(listOf(post(90), post(91)), listOf(post(1), post(91, "v2"), post(110)))
        assertEquals(listOf(1, 90, 91, 110), merged.map { it.postNumber }); assertEquals("v2", merged.first { it.id == 91 }.raw)
        val stream = (1..10).toList()
        val nonContiguousLoaded = setOf(1, 2, 9, 10)
        assertEquals(emptyList(), previousUnloadedStreamIds(stream, nonContiguousLoaded))
        assertEquals(listOf(3, 4, 5, 6, 7, 8), remainingUnloadedStreamIds(stream, nonContiguousLoaded))
        assertNull(resolveJumpPostIndex(merged, 50, allowNearestFallback = false))
        assertEquals(1, resolveJumpPostIndex(merged, 50, allowNearestFallback = true))
    }

    @Test fun markdownPreviewPreservesFormattingAndLiteralCode() {
        val rendered = MarkdownPreview.render("**bold** [reference](https://example.com/docs)\n\n```xml\n<item>:smile:</item>\n```\n\n1. first\n2. second\n\n> [!NOTE]\n> 提示内容\n\n[poll]\n# 开发环境调查\n- 选项 A\n[/poll]")
        val nodes = DiscourseAstParser.parseCookedHtml(rendered)
        assertTrue(nodes.filterIsInstance<PostBlockNode.Paragraph>().flatMap { it.rich.runs }.any { it.bold && it.text == "bold" })
        assertTrue(nodes.filterIsInstance<PostBlockNode.Paragraph>().flatMap { it.rich.runs }.any { it.href == "https://example.com/docs" })
        assertEquals("<item>:smile:</item>", nodes.filterIsInstance<PostBlockNode.CodeBlock>().single().code)
        assertTrue(nodes.filterIsInstance<PostBlockNode.BulletList>().single().ordered)
        assertEquals("note", nodes.filterIsInstance<PostBlockNode.CalloutBlock>().single().kind)
        assertEquals("开发环境调查", nodes.filterIsInstance<PostBlockNode.Unsupported>().single { it.kind == "poll" }.label)
    }

    @Test fun hiddenAndVectorContentRemainExplicitNodes() {
        val nodes = DiscourseAstParser.parseCookedHtml("<p>Visible <span class=\"spoiler\">secret</span></p><svg role=\"img\"><path d=\"M0 0L2 2\"/></svg>")
        assertFalse(nodes.filterIsInstance<PostBlockNode.Paragraph>().any { "secret" in it.text })
        assertEquals("secret", nodes.filterIsInstance<PostBlockNode.Spoiler>().single().children.filterIsInstance<PostBlockNode.Paragraph>().single().text)
        assertTrue(nodes.any { it is PostBlockNode.Unsupported && it.kind == "svg" })
    }

    @Test fun pollOptionIdsAreRetainedForRealSubmission() {
        val poll = DiscourseAstParser.parseCookedHtml("""<div class="poll" data-poll-name="survey" data-poll-type="multiple" data-poll-max="2"><ul><li data-poll-option-id="hash-a">A</li><li data-poll-option-id="hash-b">B</li></ul></div>""").single() as PostBlockNode.Poll
        assertEquals("survey", poll.name); assertEquals(listOf("hash-a", "hash-b"), poll.options.map { it.id }); assertTrue(poll.multiple)
    }

    @Test fun authorizationRejectsWrongNonceAndConsumesAValidCallback() {
        val oldKey = UserApiKeyAuthManager.getApiKey()
        try {
            val (url, nonce) = UserApiKeyAuthManager.generateAuthorizationUrl(scopes = "read")
            val params = url.substringAfter('?').split('&').associate { it.substringBefore('=') to URLDecoder.decode(it.substringAfter('='), "UTF-8") }
            val publicDer = params.getValue("public_key").lineSequence().filterNot { it.startsWith("-----") }.joinToString("")
            val publicKey = KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(publicDer)))
            fun callback(value: String): String {
                val cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding").apply { init(Cipher.ENCRYPT_MODE, publicKey) }
                val data = buildJsonObject { put("key", "fixture-key"); put("nonce", value) }.toString()
                return "discourse://auth_redirect?payload=" + URLEncoder.encode(Base64.getEncoder().encodeToString(cipher.doFinal(data.toByteArray())), "UTF-8")
            }
            assertFalse(UserApiKeyAuthManager.handleAuthRedirectUri(callback("wrong")))
            val valid = callback(nonce)
            assertTrue(UserApiKeyAuthManager.handleAuthRedirectUri(valid)); assertFalse(UserApiKeyAuthManager.handleAuthRedirectUri(valid))
            assertNull(UserApiKeyAuthManager.exportPendingPrivateKeyBase64())
        } finally { UserApiKeyAuthManager.setApiKey(oldKey) }
    }

    @Test fun boostInputStatsCountShortcodesAndUnicodeEmojisAccurately() {
        val preset = BoostInputStats.compute("✋ 俺也一样")
        assertTrue(preset.isValid)
        assertEquals(6, preset.visibleLength)
        assertEquals(1, preset.emojiCount)

        val customEmojiStats = BoostInputStats.compute(":tieba_087: :bili_057: 太强了")
        assertTrue(customEmojiStats.isValid)
        assertEquals(7, customEmojiStats.visibleLength)
        assertEquals(2, customEmojiStats.emojiCount)

        val overLength = BoostInputStats.compute("一二三四五六七八九十十一十二十三十四十五十六十七")
        assertTrue(overLength.exceedsLength)
        assertFalse(overLength.isValid)

        val overEmojis = BoostInputStats.compute("🚀🔥🎉❤️👍😆")
        assertTrue(overEmojis.exceedsEmojiLimit)
        assertFalse(overEmojis.isValid)
    }

    @Test fun boostAuthorIsIndependentOfModerationPermission() {
        val boost = PostBoostItem(id = 42L, cookedHtml = "助力", userId = 7, username = "writer", canDelete = true)
        assertFalse(boost.isBy(8, "writer"))
        assertTrue(boost.isBy(7, "renamed_writer"))
        assertTrue(boost.copy(userId = 0).isBy(7, "Writer"))
        assertFalse(boost.isBy(null, null))
    }

    @Test fun notificationReplyLabelDoesNotAttributeTheDestinationFloorToTheRecipient() {
        val reply = UserNotificationItem(id = 1, notificationType = 2, read = false,
            createdAtText = "", topicId = 42, postNumber = 12, title = "话题")
        assertEquals("回复了你", reply.typeLabel)
        assertEquals("提及了你", reply.copy(notificationType = 1).typeLabel)
        assertEquals(12, reply.postNumber)
    }

    @Test fun notificationListDistinguishesGroupedRepliesFromEmojiReactions() = runTest {
        withTransport({ url, method, _ ->
            assertEquals("GET", method)
            assertTrue(url.contains("/notifications.json"))
            200 to """
                {"notifications":[
                  {"id":1,"notification_type":2,"read":false,"topic_id":42,"post_number":12,
                   "data":{"display_username":"2 个回复","consolidated_count":2,"topic_title":"社区讨论"}},
                  {"id":2,"notification_type":25,"read":true,
                   "data":{"display_username":"reader","username2":"writer","count":2}}
                ]}
            """.trimIndent()
        }) {
            val (reply, reaction) = LinuxDoRepository.fetchUserNotifications()
            assertEquals("收到 2 条回复", reply.typeLabel)
            assertNull(reply.actorUsername)
            assertEquals(12, reply.postNumber)
            assertEquals("给你的发言加了表情", reaction.typeLabel)
            assertEquals("reader", reaction.actorUsername)
            assertEquals("", reaction.title)
        }
    }

    @Test fun reactionToggleParsesServerSnapshotAndSurfacesErrors() = runTest {
        LinuxDoRepository.clearPollVoteState()
        withTransport({ url, method, _ ->
            assertEquals("PUT", method)
            assertTrue(url.endsWith("/discourse-reactions/posts/501/custom-reactions/heart/toggle.json"))
            200 to """{"id":501,"reactions":[{"id":"heart","type":"emoji","count":5}],"current_user_reaction":{"id":"heart","type":"emoji","can_undo":true}}"""
        }) {
            val res = LinuxDoRepository.togglePostReactionDetailed(501, "heart")
            assertTrue(res.ok)
            assertEquals("heart", res.myReactionId)
            assertEquals(5, res.reactions?.single()?.count)
            val snap = LinuxDoRepository.getPostReactionSnapshot(501)
            assertNotNull(snap)
            assertEquals("heart", snap.myReactionId)
            assertEquals(5, snap.reactions.single().count)
        }

        withTransport({ _, _, _ ->
            422 to """{"errors":["不能给自己的帖子表态"]}"""
        }) {
            val failed = LinuxDoRepository.togglePostReactionDetailed(502, "heart")
            assertFalse(failed.ok)
            assertEquals("不能给自己的帖子表态", failed.errorMessage)
        }
    }

    @Test fun boostCreateAndDeleteSyncWithDiscourseBoostsRoutes() = runTest {
        LinuxDoRepository.clearPollVoteState()
        withTransport({ url, method, form ->
            assertEquals("POST", method)
            assertTrue(url.endsWith("/discourse-boosts/posts/601/boosts.json"))
            assertEquals("✋ 俺也一样 :tieba_087:", form?.get("raw"))
            200 to """{"boost":{"id":9001,"post_id":601,"cooked":"<p>✋ 俺也一样 <img src=\"/uploads/default/original/1X/tieba.png\" title=\":tieba_087:\" alt=\":tieba_087:\" class=\"emoji\"></p>","can_delete":true,"can_flag":false,"user":{"id":7,"username":"lucas","name":"Lucas","avatar_template":"/user_avatar/linux.do/lucas/{size}/1.png"}}}"""
        }) {
            val res = LinuxDoRepository.createPostBoost(601, "✋ 俺也一样 :tieba_087:")
            assertTrue(res.ok)
            assertNotNull(res.boost)
            assertEquals(9001L, res.boost?.id)
            assertEquals("✋ 俺也一样 :tieba_087:", res.boost?.plainText)
            val snap = LinuxDoRepository.getPostBoostSnapshot(601)
            assertNotNull(snap)
            assertFalse(snap.canBoost)
            assertEquals(1, snap.boosts.size)
        }

        withTransport({ url, method, _ ->
            assertEquals("DELETE", method)
            assertTrue(url.endsWith("/discourse-boosts/boosts/9001.json"))
            204 to ""
        }) {
            val del = LinuxDoRepository.deletePostBoost(601, 9001L)
            assertTrue(del.ok)
            val snap = LinuxDoRepository.getPostBoostSnapshot(601)
            assertNotNull(snap)
            assertTrue(snap.canBoost)
            assertTrue(snap.boosts.isEmpty())
        }
    }

    @Test fun boostMaxLimitErrorDisablesCanBoostAndLocalizesMessage() = runTest {
        LinuxDoRepository.clearPollVoteState()
        withTransport({ _, method, _ ->
            assertEquals("POST", method)
            422 to """{"errors":["This post has reached the maximum number of boosts."]}"""
        }) {
            val res = LinuxDoRepository.createPostBoost(699, "及时止损")
            assertFalse(res.ok)
            assertTrue(res.disableCanBoost)
            assertEquals("该楼层短评已达上限", res.errorMessage)
            val snap = LinuxDoRepository.getPostBoostSnapshot(699)
            assertNotNull(snap)
            assertFalse(snap.canBoost)
        }
    }

    @Test fun topicDetailRespectsServerCanBoostFalseAndOmitted() = runTest {
        LinuxDoRepository.clearPollVoteState()
        withTransport({ _, _, _ ->
            200 to """
                {
                  "id": 8801,
                  "title": "Boost 权限测试",
                  "slug": "boost-test",
                  "posts_count": 3,
                  "post_stream": {
                    "stream": [9101, 9102, 9103],
                    "posts": [
                      {"id": 9101, "post_number": 1, "user_id": 10, "username": "alice", "cooked": "<p>can boost</p>", "can_boost": true, "boosts": []},
                      {"id": 9102, "post_number": 2, "user_id": 11, "username": "bob", "cooked": "<p>maxed out</p>", "can_boost": false, "boosts": []},
                      {"id": 9103, "post_number": 3, "user_id": 12, "username": "carol", "cooked": "<p>omitted</p>"}
                    ]
                  }
                }
            """.trimIndent()
        }) {
            val detail = LinuxDoRepository.fetchTopicDetail(8801)
            assertNotNull(detail)
            val byId = detail.posts.associateBy { it.id }
            assertTrue(byId.getValue(9101).canBoost)
            assertFalse(byId.getValue(9102).canBoost)
            assertFalse(byId.getValue(9103).canBoost)
        }
    }

    @Test fun cookieSentinelPreservesFreshSessionCookiesOverOlderRecords() {
        CookieSentinel.clearAll()
        CookieSentinel.putCookie(
            StoredCookieRecord(
                key = CookieQuadrupleKey(name = "_t", domain = "linux.do", path = "/", hostOnly = true),
                value = "old_expired_token",
                updatedAtEpochMs = 1000L
            )
        )
        CookieSentinel.ingestRawCookieString("_t=fresh_live_token; _forum_session=fresh_session", domain = "linux.do", hostOnly = false)
        val winners = CookieSentinel.resolveWinningCookies(targetHost = "linux.do")
        assertEquals("fresh_live_token", winners["_t"]?.value)
        assertEquals("fresh_session", winners["_forum_session"]?.value)
    }

    @Test fun composerExitInterceptorGuardsTopicSwitchUntilUserConfirmsOrCancels() {
        val interceptor = do_.linux.lindo.ui.ComposerExitInterceptor()
        var navigatedToTopicId: Int? = null

        // 无打开编辑器时直接放行
        interceptor.guardNavigation { navigatedToTopicId = 101 }
        assertEquals(101, navigatedToTopicId)

        // 有未发送修改的编辑器挂载后：拦截切帖并等待用户在确认弹窗中选择「保存 / 不保存 / 取消」
        var pendingProceed: (() -> Unit)? = null
        interceptor.tryExitHandler = { proceed ->
            pendingProceed = proceed
        }

        interceptor.guardNavigation { navigatedToTopicId = 202 }
        assertEquals(101, navigatedToTopicId)
        assertNotNull(pendingProceed)

        // 用户点「取消」：不触发切帖
        pendingProceed = null
        assertEquals(101, navigatedToTopicId)

        // 用户再次点击切帖并选择「保存」或「不保存」：执行回调切换到目标帖子
        interceptor.guardNavigation { navigatedToTopicId = 303 }
        assertEquals(101, navigatedToTopicId)
        pendingProceed?.invoke()
        assertEquals(303, navigatedToTopicId)
    }

    @Test fun inlineMentionSupportsChinesePrefixFullWidthAtAndSkipsEmails() {
        val (cjkReplaced, cjkCursor) = do_.linux.lindo.ui.navigation.insertSnippetAtCursorWithMentionBoundary(
            text = "感谢@neo",
            selectionMin = 6,
            selectionMax = 6,
            snippet = "@Neo ",
            replaceMention = true
        )
        assertEquals("感谢@Neo ", cjkReplaced)
        assertEquals(7, cjkCursor)

        val (fullWidthReplaced, _) = do_.linux.lindo.ui.navigation.insertSnippetAtCursorWithMentionBoundary(
            text = "测试＠john.d",
            selectionMin = 9,
            selectionMax = 9,
            snippet = "@john.doe ",
            replaceMention = true
        )
        assertEquals("测试@john.doe ", fullWidthReplaced)

        val (emailUnchanged, _) = do_.linux.lindo.ui.navigation.insertSnippetAtCursorWithMentionBoundary(
            text = "test@gmail",
            selectionMin = 10,
            selectionMax = 10,
            snippet = "@Neo ",
            replaceMention = true
        )
        assertEquals("test@gmail@Neo ", emailUnchanged)
    }

    @Test fun sameSequenceNewerLocalDraftDoesNotTriggerFalseCloudConflict() = runTest {
        val account = owner()
        val local = ComposerDraft(
            owner = account,
            key = "new_topic",
            action = ComposerAction.NEW_TOPIC,
            title = "本地标题",
            raw = "本地较新的未同步修改",
            tags = listOf("开源推广", "LINUX-DO"),
            sequence = 12
        )
        LocalComposerDrafts.save(local)
        LocalComposerDrafts.recordSequence(account, local.key, 12)
        val session = ComposerDraftSession(local)
        withTransport({ _, _, _ ->
            200 to """{"draft_sequence":12,"draft":{"title":"本地标题","reply":"旧版云端内容","tags":["LINUX-DO","开源推广"]}}"""
        }) {
            assertNull(session.prepareWithRemote())
            assertEquals("本地较新的未同步修改", session.current.raw)
            assertEquals(12, session.savedSequence)
        }
    }

    @Test fun fetchPendingPostsParsesQueuedTopicsAndReplies() = runTest {
        val requests = mutableListOf<String>()
        withTransport({ url, method, _ ->
            assertEquals("GET", method)
            requests += url
            200 to """
                {
                  "pending_posts": [
                    {
                      "id": 901,
                      "title": "【开源推广 Lindo】新话题待审",
                      "raw_text": "这是待审核的新话题正文",
                      "category_id": 46,
                      "topic_id": null,
                      "topic_url": null,
                      "username": "jedilus",
                      "created_at": "2026-12-09T06:44:00.000Z"
                    },
                    {
                      "id": 902,
                      "title": "某个已有话题",
                      "raw_text": "这是待审核的回复",
                      "category_id": 4,
                      "topic_id": 54321,
                      "topic_url": "/t/topic/54321",
                      "username": "jedilus",
                      "created_at": "2026-12-09T06:45:00.000Z"
                    }
                  ]
                }
            """.trimIndent()
        }) {
            val pending = LinuxDoRepository.fetchPendingPosts("jedilus")
            assertEquals(listOf("https://linux.do/posts/jedilus/pending.json"), requests)
            assertEquals(2, pending.size)
            assertEquals(901L, pending[0].id)
            assertEquals("【开源推广 Lindo】新话题待审", pending[0].title)
            assertEquals(46, pending[0].categoryId)
            assertFalse(pending[0].isReply)
            assertEquals(902L, pending[1].id)
            assertEquals(54321, pending[1].topicId)
            assertTrue(pending[1].isReply)
        }
    }

    @Test fun pendingReviewTabAndPostApprovedNotificationCopyAreRegistered() {
        assertTrue(do_.linux.lindo.core.copy.UserActionFilterTab.entries.contains(do_.linux.lindo.core.copy.UserActionFilterTab.PENDING))
        assertEquals("待审核", do_.linux.lindo.core.copy.UserActionFilterTab.PENDING.labelCopy.text)
        val approvedNotif = UserNotificationItem(
            id = 2001,
            notificationType = 20,
            read = false,
            createdAtText = "1m",
            title = "已过审话题",
            actingUsername = ""
        )
        assertEquals(do_.linux.lindo.core.copy.DiscourseNotificationKind.POST_APPROVED, approvedNotif.kind)
        assertEquals("帖子已通过审核", approvedNotif.typeLabel)
    }
}
