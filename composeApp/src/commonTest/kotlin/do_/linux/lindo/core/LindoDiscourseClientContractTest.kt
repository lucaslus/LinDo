package do_.linux.lindo.core

import do_.linux.lindo.core.connect.ConnectStatsParser
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.TopicTailRefresh
import do_.linux.lindo.core.model.resolveTopicReplyCost
import do_.linux.lindo.core.network.LindoDiscourseClient
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * Behavioral BDD contract tests verifying Android's unified `LindoDiscourseClient` directly
 * against the compiled host `liblindo_core` JNI engine across all 12 Discourse domains.
 */
class LindoDiscourseClientContractTest {

    @Test
    fun bddPureDiscourseHelpersExecuteInRustAndPreserveExactContracts() {
        assertTrue(NativeLindoCoreBridge.loaded, "Host liblindo_core must be loaded in JVM unit tests")

        // Domain 2: custom range query auto-swaps reversed dates
        val query = LindoDiscourseClient.buildCustomRangeQuery(
            afterDate = "2026-06-15",
            beforeDate = "2026-06-01",
            orderBy = "views",
            categorySlug = "/develop/",
            tag = "#kotlin"
        ).getOrThrow()
        assertEquals("in:first after:2026-06-01 before:2026-06-15 order:views category:develop tags:kotlin", query)

        // Domain 3: lottery reply cost & tail ID diff
        assertEquals(
            20,
            resolveTopicReplyCost(null, listOf("抽奖"), "<p>回复自动扣除 20 社区点数参与</p>")
        )
        val loaded = listOf(
            PostItemModel(id = 10, postNumber = 1, userId = 1, username = "op", cookedHtml = "<p>a</p>"),
            PostItemModel(id = 11, postNumber = 2, userId = 2, username = "u2", cookedHtml = "<p>b</p>")
        )
        assertEquals(listOf(12, 13), TopicTailRefresh.extractNewTailIds(loaded, listOf(10, 11, 12, 12, 13)))
        assertEquals("关闭了该话题", LindoDiscourseClient.localizeSmallActionCode("closed.enabled"))

        // Domain 7: PM recipients normalization
        assertEquals(
            "alice,bob,charlie",
            LindoDiscourseClient.normalizePmRecipients("@alice，＠bob; alice charlie")
        )

        // Domain 9: inline user term extraction
        assertEquals("jedilus", LindoDiscourseClient.extractInlineUserSearchTerm("@jedilus"))
        assertEquals(null, LindoDiscourseClient.extractInlineUserSearchTerm("kotlin tags:android"))
    }

    @Test
    fun bddMultiStepSansIoAiSummaryAndFollowBatchExecuteOverRust() = runBlocking {
        // 1. Multi-step AI summary: GET 404 -> POST generate fallback
        val seenSummaryMethods = mutableListOf<String>()
        val summaryRes = LindoDiscourseClient.call(
            op = "fetch_topic_ai_summary",
            params = buildJsonObject {
                put("topicId", 9001)
                put("regenerate", false)
            },
            fallbackHttpExecutor = { spec ->
                seenSummaryMethods.add(spec.method)
                if (spec.method == "GET") {
                    LindoDiscourseClient.DiscourseHttpReply(status = 404, body = """{"errors":["not found"]}""")
                } else {
                    LindoDiscourseClient.DiscourseHttpReply(
                        status = 200,
                        body = """{"ai_topic_summary":{"summarized_text":"统一架构摘要","outdated":false,"algorithm":"gpt"}}"""
                    )
                }
            }
        ).getOrThrow().jsonObject

        assertEquals(listOf("GET", "POST"), seenSummaryMethods)
        assertEquals("统一架构摘要", summaryRes["summary"]?.jsonPrimitive?.contentOrNull)

        // 2. HttpBatch 1-RTT follow list with anonymous viewer (`myUsername = null`) must keep `isFollowing = false`
        val seenFollowUrls = mutableListOf<String>()
        val followRes = LindoDiscourseClient.call(
            op = "fetch_user_follow_list",
            params = buildJsonObject {
                put("username", "alice")
                put("kind", "following")
            },
            fallbackHttpExecutor = { spec ->
                seenFollowUrls.add(spec.url)
                LindoDiscourseClient.DiscourseHttpReply(
                    status = 200,
                    body = """[{"id":2,"username":"bob","name":"Bob","avatar_template":"/a/{size}.png"}]"""
                )
            }
        ).getOrThrow().jsonObject

        assertEquals(1, seenFollowUrls.size)
        val users = followRes["users"]?.jsonArray
        assertEquals(1, users?.size)
        assertEquals("bob", users?.first()?.jsonObject?.get("username")?.jsonPrimitive?.contentOrNull)
        assertEquals(false, users?.first()?.jsonObject?.get("isFollowing")?.jsonPrimitive?.booleanOrNull)
    }

    @Test
    fun bddDraftDeleteVerifiesSequenceConflictThroughSansIoLoop() = runBlocking {
        val methods = mutableListOf<String>()
        val res = LindoDiscourseClient.call(
            op = "delete_cloud_draft",
            params = buildJsonObject {
                put("draftKey", "topic_9001")
                put("sequence", 2)
                put("preserveNewerVersion", true)
            },
            fallbackHttpExecutor = { spec ->
                methods.add(spec.method)
                if (spec.method == "DELETE") {
                    LindoDiscourseClient.DiscourseHttpReply(200, """{"success":"OK"}""")
                } else {
                    LindoDiscourseClient.DiscourseHttpReply(
                        200,
                        """{"draft":"{\"reply\":\"newer\"}","draft_sequence":4}"""
                    )
                }
            }
        ).getOrThrow().jsonObject

        assertEquals(listOf("DELETE", "GET"), methods)
        assertEquals(true, res["deleted"]?.jsonPrimitive?.booleanOrNull)
        assertEquals(4, res["remainingSequence"]?.jsonPrimitive?.intOrNull)
    }

    @Test
    fun bddAsyncErrorDecodingConnectBaselineAndWebViewHostOwnershipContracts() {
        // 1. Structured Rust DiscourseError JSON decodes to typed DiscourseCallFailure including rateLimitedMs (C4, M2)
        val decoded = LindoDiscourseClient.parseErrorText(
            """{"code":"challenge","messageZh":"需要完成站点验证","status":403,"retryable":true,"isChallenge":true,"isUnauthenticated":false}"""
        )
        assertEquals("challenge", decoded.code)
        assertEquals(403, decoded.status)
        assertTrue(decoded.isChallenge)
        assertTrue(decoded.messageZh.contains("站点验证"))
        assertTrue(decoded.retryable)
        assertFalse(decoded.isUnauthenticated)

        val decoded429 = LindoDiscourseClient.parseErrorText(
            """{"code":"rate_limited","messageZh":"请求过于频繁，请稍后重试","status":429,"retryable":true,"isChallenge":true,"isUnauthenticated":false,"rateLimitedMs":22000}"""
        )
        assertEquals(429, decoded429.status)
        assertTrue(decoded429.isChallenge)
        assertEquals(22_000L, decoded429.rateLimitedMs)

        // C2: Local paused verification sentinels from Rust BridgeEngine must be recognized
        assertTrue(
            do_.linux.lindo.core.network.LinuxDoRepository.isLocalPausedVerificationResponse(
                "${do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX}verifying"
            )
        )
        assertTrue(
            do_.linux.lindo.core.network.LinuxDoRepository.isLocalPausedVerificationResponse(
                """{"errors":["请求较频繁"],"localCooldown":true}"""
            )
        )

        // 2. Connect session baseline preserves non-zero session counts
        val baseline = ConnectStatsParser.buildSessionBaselineReport(7, 42)
        assertEquals(7, baseline.topicsEntered)
        assertEquals(42, baseline.postsRead)
        assertFalse(baseline.isLiveConnectData)

        // 3. Old Activity unregisterWebViewHost(oldExec) must NEVER clear new Activity's active executor
        val oldExec = object : LindoWebViewHostExecutor {
            override fun onWebViewCommand(reqId: Long, method: String, paramsJson: String, timeoutMs: Long) {}
        }
        val newExec = object : LindoWebViewHostExecutor {
            override fun onWebViewCommand(reqId: Long, method: String, paramsJson: String, timeoutMs: Long) {}
        }
        assertTrue(NativeLindoCoreBridge.registerWebViewHost(oldExec))
        assertTrue(NativeLindoCoreBridge.registerWebViewHost(newExec))
        assertFalse(NativeLindoCoreBridge.unregisterWebViewHost(oldExec))
        assertTrue(NativeLindoCoreBridge.isWebViewHostRegistered())
        assertTrue(NativeLindoCoreBridge.unregisterWebViewHost(newExec))
        assertFalse(NativeLindoCoreBridge.isWebViewHostRegistered())

        // 4. Form entry normalization maps indexed Rack array keys to [] matching Rust bridge.rs
        val entries = LindoDiscourseClient.normalizeFormEntries(
            mapOf("tags[1]" to "b", "tags[0]" to "a", "options[0]" to "opt1", "title" to "hi")
        )
        assertEquals(
            listOf("options[]" to "opt1", "tags[]" to "a", "tags[]" to "b", "title" to "hi"),
            entries
        )

        // 5. QR login deep-link bridge stores & consumes URI once for explicit confirmation
        val sampleQr = "lindo://qr-login?v=2&k=ak&o=otp&u=alice&exp=9999999999999"
        assertTrue(do_.linux.lindo.core.links.PlatformDeepLinkBridge.publishQrLogin(sampleQr))
        assertEquals(sampleQr, do_.linux.lindo.core.links.PlatformDeepLinkBridge.consumeQrLogin(sampleQr))
        assertEquals(null, do_.linux.lindo.core.links.PlatformDeepLinkBridge.consumeQrLogin())
    }
}
