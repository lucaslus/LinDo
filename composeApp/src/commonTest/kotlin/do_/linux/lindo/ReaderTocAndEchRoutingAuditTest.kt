package do_.linux.lindo

import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.model.TopicRepliesFilterMode
import do_.linux.lindo.core.session.AuthenticatedUserProfile
import do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX
import do_.linux.lindo.core.cf.CookieSentinel
import do_.linux.lindo.core.network.EchRoutingPolicy
import do_.linux.lindo.core.network.EchRuntimeSnapshot
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.NotificationReadCoordinator
import do_.linux.lindo.core.network.SmartDohDns
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import do_.linux.lindo.core.render.DiscourseAstParser
import do_.linux.lindo.core.render.PostBlockNode
import do_.linux.lindo.ui.computeSiblingTocStartIndices
import do_.linux.lindo.ui.countTocHeadingsInNodes
import do_.linux.lindo.ui.extractTopicTocHeadings
import do_.linux.lindo.ui.composer.resolveRetryFilterMode
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import okhttp3.OkHttpClient
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URI
import java.nio.file.Files
import kotlin.test.*

class ReaderTocAndEchRoutingAuditTest {

    @BeforeTest
    fun reset() {
        NetworkRecoveryPolicy.androidEnabled = false
        NetworkRecoveryPolicy.androidVerifying = false
        UserApiKeyAuthManager.webViewHttpExecutor = null
        UserApiKeyAuthManager.requireBrowserTransportOnly = false
        UserApiKeyAuthManager.logout()
        CookieSentinel.clearAll()
        NotificationReadCoordinator.clear()
        LinuxDoRepository.clearUserSessionCaches()
        LinuxDoRepository.clearChallengeCooldown()
        LinuxDoRepository.clearTransientRateLimit()
        EchRoutingPolicy.resetForTest()
        LinDoDiagnosticLogger.resetForTest()
    }

    @AfterTest
    fun cleanup() = reset()

    @Test
    fun readerFilterRetryPreservesSummaryTargetInsteadOfTogglingOnlyOp() {
        assertEquals(
            TopicRepliesFilterMode.SUMMARY,
            resolveRetryFilterMode(TopicRepliesFilterMode.ALL, TopicRepliesFilterMode.SUMMARY)
        )
        assertEquals(
            TopicRepliesFilterMode.ONLY_OP,
            resolveRetryFilterMode(TopicRepliesFilterMode.SUMMARY, TopicRepliesFilterMode.ONLY_OP)
        )
        assertEquals(
            TopicRepliesFilterMode.ALL,
            resolveRetryFilterMode(TopicRepliesFilterMode.SUMMARY, TopicRepliesFilterMode.ALL)
        )
        assertEquals(
            TopicRepliesFilterMode.ONLY_OP,
            resolveRetryFilterMode(TopicRepliesFilterMode.ALL, null)
        )
        assertEquals(
            TopicRepliesFilterMode.ALL,
            resolveRetryFilterMode(TopicRepliesFilterMode.ONLY_OP, null)
        )
    }

    @Test
    fun tocHeadingIndexComputationMatchesExtractTopicTocHeadingsAcrossCalloutsAndDetails() {
        val html = """
            <h2>一、开篇</h2>
            <p>普通正文</p>
            <details>
              <summary>展开看更多</summary>
              <h3>二、折叠内标题 A</h3>
              <blockquote>
                <p>[!tip] 嵌套提示框</p>
                <h4>三、嵌套 Callout 内标题 B</h4>
              </blockquote>
            </details>
            <h2>四、末尾总结</h2>
        """.trimIndent()

        val extracted = extractTopicTocHeadings(html)
        assertEquals(
            listOf(2 to "一、开篇", 3 to "二、折叠内标题 A", 4 to "三、嵌套 Callout 内标题 B", 2 to "四、末尾总结"),
            extracted
        )

        val nodes = DiscourseAstParser.parseCookedHtml(html)
        assertEquals(extracted.size, countTocHeadingsInNodes(nodes))

        val assignedIndices = mutableListOf<Pair<Int, String>>()
        fun walk(list: List<PostBlockNode>, startIdx: Int) {
            val starts = computeSiblingTocStartIndices(list, startIdx)
            list.forEachIndexed { idx, node ->
                val nodeStart = starts[idx]
                when (node) {
                    is PostBlockNode.Heading -> if (node.text.isNotBlank()) assignedIndices += nodeStart to node.text.trim()
                    is PostBlockNode.CalloutBlock -> walk(node.children, nodeStart)
                    is PostBlockNode.DetailsSpoilerBlock -> walk(node.children, nodeStart)
                    else -> Unit
                }
            }
        }
        walk(nodes, 0)
        assertEquals(
            listOf(0 to "一、开篇", 1 to "二、折叠内标题 A", 2 to "三、嵌套 Callout 内标题 B", 3 to "四、末尾总结"),
            assignedIndices
        )
    }

    @Test
    fun permanentPerItemNotificationErrorDoesNotHeadOfLineBlockQueueDrain() = runTest {
        assertTrue(LinuxDoRepository.isPermanentPerItemNotificationReadError(404 to """{"errors":["not found"]}"""))
        assertTrue(LinuxDoRepository.isPermanentPerItemNotificationReadError(410 to ""))
        assertTrue(LinuxDoRepository.isPermanentPerItemNotificationReadError(422 to """{"errors":["invalid"]}"""))
        assertFalse(LinuxDoRepository.isPermanentPerItemNotificationReadError(404 to "${CF_MITIGATED_CHALLENGE_PREFIX}html"))
        assertFalse(LinuxDoRepository.isPermanentPerItemNotificationReadError(404 to "<html><title>Just a moment...</title></html>"))
        assertFalse(LinuxDoRepository.isPermanentPerItemNotificationReadError(429 to """{"errors":["rate limited"]}"""))
        assertFalse(LinuxDoRepository.isPermanentPerItemNotificationReadError(503 to "unavailable"))
        assertFalse(LinuxDoRepository.isPermanentPerItemNotificationReadError(null))

        UserApiKeyAuthManager.restorePersistedSession(
            profile = AuthenticatedUserProfile(username = "alice", displayName = "Alice"),
            apiKey = null,
            rawCookies = "_t=valid_test_token; _forum_session=abc"
        )
        NotificationReadCoordinator.ensureOwner("alice")
        NotificationReadCoordinator.acknowledgeSingleRead(1001)
        NotificationReadCoordinator.acknowledgeSingleRead(1002)
        NotificationReadCoordinator.acknowledgeSingleRead(1003)

        val attempted = java.util.Collections.synchronizedList(mutableListOf<String>())
        val allThreeDispatched = java.util.concurrent.CountDownLatch(3)
        UserApiKeyAuthManager.webViewHttpExecutor = { _, method, form, _ ->
            val id = form?.get("id").orEmpty()
            attempted += "$method:$id"
            allThreeDispatched.countDown()
            when (id) {
                "1001" -> 404 to """{"errors":["deleted notification"]}""" // Permanent per-item error -> discard & continue
                "1002" -> 200 to """{"success":"OK"}"""                  // Succeeds!
                "1003" -> 503 to "temporary outage"                      // Transient -> stop & keep queued
                else -> 200 to """{"success":"OK"}"""
            }
        }

        LinuxDoRepository.drainPendingNotificationReadsAsync()
        assertTrue(
            allThreeDispatched.await(5, java.util.concurrent.TimeUnit.SECONDS),
            "Expected all 3 pending notification reads to be attempted; got $attempted"
        )
        // Wait briefly for the post-response coordinator update after the 3rd callback returns
        val deadlineMs = System.currentTimeMillis() + 3_000L
        while (System.currentTimeMillis() < deadlineMs && NotificationReadCoordinator.snapshotPendingIds() != listOf(1003)) {
            Thread.sleep(10L)
        }

        assertEquals(listOf("PUT:1001", "PUT:1002", "PUT:1003"), attempted.toList())
        assertEquals(listOf(1003), NotificationReadCoordinator.snapshotPendingIds())
    }

    @Test
    fun diagnosticLoggerAsyncPersistenceWritesAndLoadsCleanly() {
        val tempDir = Files.createTempDirectory("lindo_diag_async_test").toFile()
        try {
            LinDoDiagnosticLogger.configurePersistence(tempDir, platformInfo = "AsyncTestOS", loadAsync = true)
            LinDoDiagnosticLogger.info(DiagnosticCategory.SYSTEM, "Boot", "Async log line 1")
            LinDoDiagnosticLogger.warn(DiagnosticCategory.NETWORK, "Bridge", "Async log line 2")
            LinDoDiagnosticLogger.flushPendingDiskWritesForTest()

            assertTrue(LinDoDiagnosticLogger.persistedFileSizeBytes() > 0L)
            LinDoDiagnosticLogger.resetForTest()
            assertEquals(0, LinDoDiagnosticLogger.entryCount())
            assertEquals(0L, LinDoDiagnosticLogger.persistedFileSizeBytes())

            LinDoDiagnosticLogger.configurePersistence(tempDir, platformInfo = "AsyncTestOS", loadAsync = true)
            LinDoDiagnosticLogger.flushPendingDiskWritesForTest()
            assertTrue(LinDoDiagnosticLogger.entryCount() >= 2)
            assertTrue(LinDoDiagnosticLogger.persistedFileSizeBytes() > 0L)

            LinDoDiagnosticLogger.clearAllLogs()
            LinDoDiagnosticLogger.flushPendingDiskWritesForTest()
            assertEquals(0, LinDoDiagnosticLogger.entryCount())
            assertEquals(0L, LinDoDiagnosticLogger.persistedFileSizeBytes())

            // Concurrent log + clearAllLogs + configurePersistence(loadAsync=true) must keep
            // memory and disk strictly consistent with zero enqueue ordering races.
            val threads = (0 until 4).map { tid ->
                Thread {
                    repeat(25) { i ->
                        LinDoDiagnosticLogger.info(DiagnosticCategory.SYSTEM, "Race$tid", "msg-$tid-$i")
                        if (i == 12 && tid == 0) {
                            LinDoDiagnosticLogger.clearAllLogs()
                        }
                    }
                }
            }
            threads.forEach { it.start() }
            threads.forEach { it.join(5_000L) }
            LinDoDiagnosticLogger.clearAllLogs()
            LinDoDiagnosticLogger.flushPendingDiskWritesForTest()
            assertEquals(0, LinDoDiagnosticLogger.entryCount())
            assertEquals(0L, LinDoDiagnosticLogger.persistedFileSizeBytes())
            assertFalse(java.io.File(tempDir, "lindo_diagnostic.log").exists())
        } finally {
            LinDoDiagnosticLogger.resetForTest()
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun applyLinDoEchAndDohRoutesForumHostsThroughLocalGatewayWhenActive() {
        val client = LinuxDoRepository.applyLinDoEchAndDoh(OkHttpClient.Builder()).build()
        assertSame(SmartDohDns, client.dns)

        EchRoutingPolicy.publishSnapshot(
            EchRuntimeSnapshot(
                supported = true,
                active = true,
                listenPort = 18443
            )
        )
        val routed = client.proxySelector.select(URI("https://linux.do/uploads/short-url/test.zip"))
        assertEquals(1, routed.size)
        assertEquals(Proxy.Type.HTTP, routed.first().type())
        val addr = routed.first().address() as InetSocketAddress
        assertEquals("127.0.0.1", addr.hostString)
        assertEquals(18443, addr.port)

        // Non-forum hosts bypass the ECH gateway
        val external = client.proxySelector.select(URI("https://cdn.example.com/file.zip"))
        assertTrue(external.none { (it.address() as? InetSocketAddress)?.port == 18443 })
    }
}
