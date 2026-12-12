package do_.linux.lindo

import do_.linux.lindo.core.copy.LinDoAuthCopy
import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.TopicUser
import do_.linux.lindo.core.network.EchRoutingMode
import do_.linux.lindo.core.network.SmartDohDns
import do_.linux.lindo.core.network.decideEchGatewayRoute
import do_.linux.lindo.core.network.isFakeOrTunIpv4String
import do_.linux.lindo.core.site.IncomingDeepLinkBus
import do_.linux.lindo.core.site.MarkdownExportScope
import do_.linux.lindo.core.site.TopicMarkdownExporter
import do_.linux.lindo.ui.CommunityCustomization
import do_.linux.lindo.ui.FeedSortFilter
import do_.linux.lindo.ui.TopicReaderLayoutMode
import do_.linux.lindo.ui.resolveGuestLoginPromptForUrl
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PlanAFixesAndFeaturesTest {

    @AfterTest
    fun tearDown() {
        IncomingDeepLinkBus.resetForTest()
        SmartDohDns.updateCustomDohUrl("")
        CommunityCustomization.restore(showMotto = false, keepTopics = false, order = null)
    }

    @Test
    fun customDohValidationNormalizesValidUrlsAndRejectsInvalidOnes() {
        assertEquals("", SmartDohDns.normalizeCustomDohUrl("   ").getOrThrow())
        assertEquals(
            "https://dns.alidns.com/dns-query",
            SmartDohDns.normalizeCustomDohUrl("https://DNS.ALIDNS.COM/").getOrThrow()
        )
        assertEquals(
            "https://doh.pub/resolve",
            SmartDohDns.normalizeCustomDohUrl("https://doh.pub:443/resolve").getOrThrow()
        )
        assertEquals(
            "https://dns.example.com:8443/dns-query",
            SmartDohDns.normalizeCustomDohUrl("https://dns.example.com:8443").getOrThrow()
        )
        assertTrue(SmartDohDns.normalizeCustomDohUrl("http://dns.alidns.com/dns-query").isFailure)
        assertTrue(SmartDohDns.normalizeCustomDohUrl("https://localhost/dns-query").isFailure)
        assertTrue(SmartDohDns.normalizeCustomDohUrl("https://user:pass@dns.example.com/dns-query").isFailure)
    }

    @Test
    fun smartAutoYieldsToUpstreamFakeIpRouterAndSystemDefaultDisablesEch() {
        assertTrue(isFakeOrTunIpv4String("198.18.0.42"))
        assertTrue(isFakeOrTunIpv4String("172.19.0.1"))
        assertFalse(isFakeOrTunIpv4String("104.18.12.34"))

        val fakeIpDecision = decideEchGatewayRoute(
            mode = EchRoutingMode.SMART_AUTO,
            vpnNow = false,
            hasSysProxy = false,
            canBindPhys = false,
            upstreamFakeIpDetected = true
        )
        assertFalse(fakeIpDecision.shouldRun)

        val sysDefault = decideEchGatewayRoute(
            mode = EchRoutingMode.SYSTEM_DEFAULT,
            vpnNow = false,
            hasSysProxy = false,
            canBindPhys = false
        )
        assertFalse(sysDefault.shouldRun)
    }

    @Test
    fun markdownExporterBuildsFrontmatterAndFallbackHtmlAcrossScopes() {
        val summary = TopicSummary(
            id = 3338770,
            title = "LinDo 反馈汇总",
            categoryName = "开发调优",
            tags = listOf("lindo", "feedback"),
            postsCount = 2,
            views = 123,
            likeCount = 9,
            originalPoster = TopicUser(id = 1, username = "lucas", displayName = "Lucas")
        )
        val posts = listOf(
            PostItemModel(
                id = 10,
                postNumber = 1,
                userId = 1,
                username = "lucas",
                displayName = "Lucas",
                cookedHtml = "<h2>摘要</h2><p>支持 <strong>Markdown</strong> 与 <a href=\"/apps\">微应用</a></p><pre><code class=\"lang-kt\">println(1)</code></pre>",
                createdAtText = "刚刚"
            ),
            PostItemModel(
                id = 11,
                postNumber = 2,
                userId = 2,
                username = "alice",
                displayName = "Alice",
                replyToPostNumber = 1,
                replyToUsername = "lucas",
                cookedHtml = "<p>很赞！</p>",
                createdAtText = "1 分钟前"
            )
        )
        val detail = TopicDetailModel(
            id = 3338770,
            title = "LinDo 反馈汇总",
            categoryName = "开发调优",
            tags = listOf("lindo", "feedback"),
            views = 123,
            likeCount = 9,
            postsCount = 2,
            posts = posts,
            originalPosterUsername = "lucas"
        )

        assertTrue(TopicMarkdownExporter.buildFileName(3338770, "A/B:C?").startsWith("lindo-3338770-"))
        assertTrue(TopicMarkdownExporter.buildFileName(3338770, "A/B:C?").endsWith(".md"))

        val opDoc = TopicMarkdownExporter.buildDocument(summary, detail, posts, MarkdownExportScope.OP)
        assertTrue(opDoc.contains("topic_id: 3338770"))
        assertTrue(opDoc.contains("## #1"))
        assertTrue(opDoc.contains("```kt\nprintln(1)\n```"))
        assertTrue(opDoc.contains("[微应用](https://linux.do/apps)"))
        assertFalse(opDoc.contains("## #2"))

        val loadedDoc = TopicMarkdownExporter.buildDocument(summary, detail, posts, MarkdownExportScope.LOADED)
        assertTrue(loadedDoc.contains("## #1"))
        assertTrue(loadedDoc.contains("## #2"))
        assertTrue(loadedDoc.contains("回复 #1 @lucas"))

        val rawDoc = TopicMarkdownExporter.buildDocument(
            summary = summary,
            detail = detail,
            posts = posts,
            scope = MarkdownExportScope.FULL_RAW,
            fullTopicRaw = "lucas | #1\n\n整帖原始文本"
        )
        assertTrue(rawDoc.contains("整帖原始文本"))
    }

    @Test
    fun customizationRestoresNewReadingAndGuestFieldsSafely() {
        CommunityCustomization.restore(
            showMotto = false,
            keepTopics = true,
            order = null,
            expandInlineReplies = false,
            topicLayout = "official",
            directGuestBrowse = false
        )
        val prefs = CommunityCustomization.preferences
        assertFalse(prefs.expandInlineReplies)
        assertEquals(TopicReaderLayoutMode.OFFICIAL, prefs.topicLayout)
        assertFalse(prefs.directGuestBrowse)
    }

    @Test
    fun createdSortFilterAndMicroAppsGuestPromptAndAppLinksBusWork() {
        assertEquals("首发", FeedSortFilter.CREATED.label)
        assertEquals("created.json", FeedSortFilter.CREATED.apiPath)

        val appsPrompt = resolveGuestLoginPromptForUrl("https://linux.do/apps")
        assertNotNull(appsPrompt)
        assertEquals(LinDoAuthCopy.GUEST_MICRO_APPS_TITLE.text, appsPrompt.title)
        assertNotNull(resolveGuestLoginPromptForUrl("https://mapp.linux.do/demo"))
        assertNotNull(resolveGuestLoginPromptForUrl("https://app.linux.do/"))

        assertFalse(IncomingDeepLinkBus.dispatch("https://evil.example.com/t/topic/1"))
        assertNull(IncomingDeepLinkBus.pendingUrl)

        assertTrue(IncomingDeepLinkBus.dispatch("https://linux.do/t/topic/3338770/12"))
        assertEquals("https://linux.do/t/topic/3338770/12", IncomingDeepLinkBus.consume())
        assertNull(IncomingDeepLinkBus.consume())
    }
}
