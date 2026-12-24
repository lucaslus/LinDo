package do_.linux.lindo

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.WebView
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.core.view.descendants
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.network.ApiFailureKind
import do_.linux.lindo.core.network.ApiReadException
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.network.CookieSentinel
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.QrLoginManager
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.network.PostSubmission
import do_.linux.lindo.core.network.UserApiKeyAuthManager
import do_.linux.lindo.ech.EchGatewayManager
import do_.linux.lindo.ui.VerificationDialogResult
import do_.linux.lindo.ui.VerificationModalTestTags
import do_.linux.lindo.ui.PlatformSessionRecovery
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayInputStream
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

@RunWith(AndroidJUnit4::class)
class CloudflareShieldSimulationInstrumentedTest {

    @get:Rule
    val composeRule = createEmptyComposeRule()

    private var scenario: ActivityScenario<MainActivity>? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    internal data class InterceptedHit(
        val role: MainActivity.WebViewHostRole,
        val method: String,
        val path: String,
        val url: String,
        val cfClearance: String?,
        val isMainFrame: Boolean
    )

    private val hits = CopyOnWriteArrayList<InterceptedHit>()

    @Before
    fun setUp() {
        hits.clear()
        EchGatewayManager.testForceSystemDefault = true
        MainActivity.webViewTestInterceptor = null
        LinDoDiagnosticLogger.clearAllLogs()
        NetworkPolicyEngine.resetForTesting()
        CfClearanceAuthority.reset()
        CookieSentinel.clearAll()
        LinuxDoRepository.clearTransientRateLimit()
        LinuxDoRepository.clearChallengeCooldown()
        NetworkRecoveryPolicy.androidVerifying = false
        PlatformSessionRecovery.verifying = false
        PlatformSessionRecovery.verifyPillVisible = false
        PlatformSessionRecovery.forumConnection.reset()
    }

    @After
    fun tearDown() {
        try {
            scenario?.let { active ->
                val destroyed = androidx.lifecycle.Lifecycle.State.DESTROYED
                if (active.state != destroyed) {
                    // Finish the real activity before AndroidX tries to resume its helper activity.
                    active.onActivity { it.finish() }
                    val deadline = android.os.SystemClock.elapsedRealtime() + 5_000L
                    while (active.state != destroyed && android.os.SystemClock.elapsedRealtime() < deadline) {
                        android.os.SystemClock.sleep(25L)
                    }
                    assertEquals("Fixture activity must shut down", destroyed, active.state)
                }
                active.close()
            }
        } finally {
            scenario = null
            MainActivity.webViewTestInterceptor = null
            EchGatewayManager.testForceSystemDefault = false
            NetworkPolicyEngine.resetForTesting()
            CfClearanceAuthority.reset()
            LinuxDoRepository.clearTransientRateLimit()
            LinuxDoRepository.clearChallengeCooldown()
        }
    }

    private fun seedLoggedInPrefsAndCookies(initialCf: String? = null) {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = KeystorePreferences(context)
        val nativeUa = do_.linux.lindo.core.network.sanitizeAndroidWebViewUserAgent(
            WebSettings.getDefaultUserAgent(context)
        )
        prefs.edit()
            .clear()
            .putString("user_agent", nativeUa)
            .putString("username", "jedilus")
            .putString("display_name", "jedilus")
            .putInt("user_id", 42)
            .putInt("trust_level", 3)
            .putString("raw_cookies", "_t=sim_session_t_token; _forum_session=sim_forum_sess")
            .putBoolean("ui_enable_animations", false)
            .commit()

        val latch = CountDownLatch(1)
        mainHandler.post {
            runCatching {
                val cm = CookieManager.getInstance()
                cm.setAcceptCookie(true)
                cm.removeAllCookies {
                    cm.setCookie("https://linux.do", "_t=sim_session_t_token; Domain=.linux.do; Path=/; Secure; HttpOnly")
                    cm.setCookie("https://linux.do", "_forum_session=sim_forum_sess; Domain=.linux.do; Path=/; Secure; HttpOnly")
                    if (!initialCf.isNullOrBlank()) {
                        cm.setCookie("https://linux.do", "cf_clearance=$initialCf; Domain=.linux.do; Path=/; Secure")
                    }
                    cm.flush()
                    latch.countDown()
                }
            }.onFailure { latch.countDown() }
        }
        latch.await(5, TimeUnit.SECONDS)
        if (!initialCf.isNullOrBlank()) {
            CookieSentinel.syncFromAuthoritativeBrowserCookieString(
                "_t=sim_session_t_token; _forum_session=sim_forum_sess; cf_clearance=$initialCf",
                verified = true
            )
        } else {
            CookieSentinel.syncFromAuthoritativeBrowserCookieString(
                "_t=sim_session_t_token; _forum_session=sim_forum_sess",
                verified = false
            )
        }
    }

    private fun readLiveCfClearance(): String? {
        val raw = runCatching { CookieManager.getInstance().getCookie("https://linux.do").orEmpty() }.getOrDefault("")
        return raw.split(';')
            .map { it.trim() }
            .lastOrNull { it.startsWith("cf_clearance=") }
            ?.substringAfter('=')
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
    }

    private fun jsonResp(status: Int, reason: String, body: String, extraHeaders: Map<String, String> = emptyMap()): WebResourceResponse {
        val headers = LinkedHashMap<String, String>().apply {
            put("Access-Control-Allow-Origin", "https://linux.do")
            put("Cache-Control", "no-store")
            putAll(extraHeaders)
        }
        return WebResourceResponse("application/json", "utf-8", status, reason, headers, ByteArrayInputStream(body.toByteArray(Charsets.UTF_8)))
    }

    private fun htmlResp(status: Int, reason: String, html: String, extraHeaders: Map<String, String> = emptyMap()): WebResourceResponse {
        val headers = LinkedHashMap<String, String>().apply {
            put("Cache-Control", "no-store")
            putAll(extraHeaders)
        }
        return WebResourceResponse("text/html", "utf-8", status, reason, headers, ByteArrayInputStream(html.toByteArray(Charsets.UTF_8)))
    }

    private fun empty204(): WebResourceResponse =
        WebResourceResponse("text/plain", "utf-8", 204, "No Content", mapOf("Cache-Control" to "no-store"), ByteArrayInputStream(ByteArray(0)))

    private fun bridgeBootstrap200Resp(): WebResourceResponse = htmlResp(
        status = 200,
        reason = "OK",
        html = """<!doctype html><html><head><meta name="csrf-token" content="sim_csrf_token_ok"><title>LINUX DO</title></head><body class="discourse-root"><div id="main-outlet">ready</div></body></html>"""
    )

    private fun origin404Resp(): WebResourceResponse = htmlResp(
        status = 404,
        reason = "Not Found",
        html = """<!doctype html><html><head><meta name="csrf-token" content="sim_csrf_404"><title>页面不存在 - LINUX DO</title></head><body><div class="page-not-found">抱歉，该页面不存在</div></body></html>"""
    )

    private fun challengeResp(status: Int, interactive: Boolean = true, autoSubmitAfterMs: Long? = null): WebResourceResponse {
        val widgetMarkup = if (interactive) {
            """<div id="challenge-stage"><div class="cf-turnstile"></div><iframe src="https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/g/turnstile/v1"></iframe></div>
               <script>setTimeout(function(){ window.postMessage('interactiveBegin', '*'); }, 60);</script>"""
        } else {
            """<div id="challenge-running">Checking your browser...</div>"""
        }
        val autoNavScript = if (autoSubmitAfterMs != null) {
            """<script>setTimeout(function(){ window.location.replace('https://linux.do/challenge'); }, $autoSubmitAfterMs);</script>"""
        } else {
            ""
        }
        val html = """<!doctype html><html dir="ltr"><head><title>Just a moment...</title></head>
            <body>$widgetMarkup<script>window._cf_chl_opt={cType:'managed'};</script>$autoNavScript</body></html>""".trimIndent()
        return htmlResp(
            status = status,
            reason = if (status == 429) "Too Many Requests" else "Forbidden",
            html = html,
            extraHeaders = mapOf("cf-mitigated" to "challenge")
        )
    }

    private fun countVerifyCompletions(): Int =
        LinDoDiagnosticLogger.snapshotEntries().count { entry ->
            (entry.tag == "SiteVerify" || entry.tag == "SilentVerify") &&
                entry.summary.contains("Cloudflare verification completed") &&
                !entry.summary.contains("outcome=skipped:")
        }

    private fun launchAndWaitReady() {
        scenario = ActivityScenario.launch(MainActivity::class.java)
        composeRule.waitUntil(timeoutMillis = 15_000L) {
            UserApiKeyAuthManager.webViewHttpExecutor != null &&
                MainActivity.isApiWebViewReadyForTest()
        }
        val settleStart = System.currentTimeMillis()
        composeRule.waitUntil(timeoutMillis = 5_000L) {
            System.currentTimeMillis() - settleStart >= 800L
        }
    }

    private fun executeViaBridgeSync(
        url: String,
        method: String = "GET",
        formParams: Map<String, String>? = null,
        headers: Map<String, String> = mapOf("Accept" to "application/json", "X-Requested-With" to "XMLHttpRequest"),
        timeoutMs: Long = 35_000L
    ): Pair<Int, String>? {
        val exec = UserApiKeyAuthManager.webViewHttpExecutor ?: error("webViewHttpExecutor is null")
        val resRef = AtomicReference<Pair<Int, String>?>(null)
        val done = AtomicBoolean(false)
        CoroutineScope(Dispatchers.IO).launch {
            try {
                resRef.set(exec(url, method, formParams, headers))
            } finally {
                done.set(true)
            }
        }
        composeRule.waitUntil(timeoutMillis = timeoutMs) { done.get() }
        return resRef.get()
    }

    // scripts/test-android-session-restart.sh launches separate processes without seeding a login.
    @Test fun webLoginSurvivesProcessDeath() {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val args = InstrumentationRegistry.getArguments()
        val phase = args.getString("restartStep") ?: return org.junit.Assume.assumeTrue("Use restart test runner", false)
        org.junit.Assume.assumeTrue("Isolated emulator package only", ctx.packageName.endsWith(".restartlab"))
        val prefs = KeystorePreferences(ctx)
        val logins = java.util.concurrent.atomic.AtomicInteger()
        val identity = """{"id":81,"username":"window_user","name":"Fixture","trust_level":1}"""
        val valid = """{"current_user":$identity}"""
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.isForMainFrame -> {
                    if (req.url.path == "/login") {
                        logins.incrementAndGet()
                        htmlResp(200, "OK", """<script>location.replace('/confirmed')</script>""")
                    } else htmlResp(200, "OK", """<script>document.cookie="_t=fixture_login; Path=/; Secure"</script><script id="data-preloaded" type="application/json">{"currentUser":$identity}</script>""")
                }
                req.isForMainFrame -> bridgeBootstrap200Resp()
                req.url.path == "/session/current.json" -> if (phase == "login") jsonResp(200, "OK", valid)
                    else jsonResp(503, "Unavailable", "{}")
                req.url.path == "/latest.json" -> jsonResp(200, "OK", """{"users":[],"topic_list":{"topics":[]}}""")
                else -> jsonResp(200, "OK", "{}")
            }
        }
        if (phase == "signedOut") {
            launchAndWaitReady()
            assertFalse(UserApiKeyAuthManager.isAuthorized())
            assertNull(UserApiKeyAuthManager.currentUser)
            assertNull(prefs.getString("username", null))
            assertFalse(prefs.getString("raw_cookies", "").orEmpty().contains("_t=fixture_login"))
            assertEquals(0, logins.get())
            composeRule.onNodeWithText("使用 Linuxdo 登录").assertExists()
            return
        }
        if (phase == "remembered") {
            ctx.getSharedPreferences("lindo_startup", 0).edit().putString("guest_v1", "BROWSE").commit()
        }
        if (phase == "missing") {
            // Simulate a previous version clearing the profile while the matching session survived.
            prefs.edit().remove("username").commit()
        }
        if (phase == "legacy") {
            // An incompatible non-account preference must never interrupt restoring a valid login.
            prefs.edit().putString("ui_font_scale_v4", "0.95").commit()
        }
        if (phase == "login") {
            assertTrue("Run in a fresh lab package", !prefs.contains("username"))
        } else {
            if (phase != "missing") assertEquals("Lost stored profile before Activity startup", "window_user", prefs.getString("username", null))
            assertTrue("Missing saved login", prefs.getString("raw_cookies", "")!!.contains("_t=fixture_login"))
        }
        launchAndWaitReady()
        if (phase == "login") {
            composeRule.waitUntil(8_000L) { composeRule.onAllNodesWithText("使用 Linuxdo 登录").fetchSemanticsNodes().isNotEmpty() }
            composeRule.onNodeWithText("使用 Linuxdo 登录").performClick()
            composeRule.waitUntil(15_000L) { UserApiKeyAuthManager.currentUser?.username == "window_user" }
            assertEquals(1, logins.get())
        } else {
            assertEquals("Did not restore active session from disk", "window_user", UserApiKeyAuthManager.currentUser?.username)
            assertEquals(0, logins.get())
        }
        composeRule.waitUntil(12_000L) { composeRule.onAllNodesWithTag("home_top_glass_bar").fetchSemanticsNodes().isNotEmpty() }
        if (phase != "missing") assertEquals("window_user", prefs.getString("username", null))
        assertTrue("Active token must survive restart", UserApiKeyAuthManager.hasValidWebSessionCookie())
        assertTrue("Expected encrypted session to persist", prefs.getString("raw_cookies", "")!!.contains("_t=fixture_login"))
        assertTrue(composeRule.onAllNodesWithText("使用 Linuxdo 登录").fetchSemanticsNodes().isEmpty())
        if (phase == "logout") {
            scenario!!.onActivity { UserApiKeyAuthManager.logout() }
            composeRule.waitUntil(5_000L) {
                !UserApiKeyAuthManager.isAuthorized() && !prefs.contains("username") &&
                    !prefs.getString("raw_cookies", "").orEmpty().contains("_t=fixture_login")
            }
        }
    }

    // No third-party challenge or live login is requested by these tests.
    private fun loginPageFixture(delayMs: Long = 0, release: CountDownLatch? = null): java.util.concurrent.atomic.AtomicInteger {
        val loads = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.isForMainFrame -> {
                    loads.incrementAndGet()
                    release?.await(10, TimeUnit.SECONDS)
                    if (delayMs > 0) Thread.sleep(delayMs)
                    htmlResp(200, "OK", """<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
                        <style>body{overflow:hidden;margin:0}main{width:360px;height:800px;position:fixed;left:50%;top:50%;
                        transform:translate(-50%,-50%);background:#ddd;color:#222}div{height:705px;background:#678}input{height:24px}</style>
                        <main id="panel"><b>示例图片说明</b><div></div><input placeholder="示例"><button>确认</button></main>""")
                }
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", """{"users":[],"topic_list":{"topics":[]}}""")
            }
        }
        launchAndWaitReady()
        scenario!!.onActivity { UserApiKeyAuthManager.logout() }
        composeRule.waitUntil(8_000) { composeRule.onAllNodesWithText("使用 Linuxdo 登录").fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithText("使用 Linuxdo 登录").performClick()
        return loads
    }

    private fun loginViewMetric(script: String): String {
        val result = java.util.concurrent.atomic.AtomicReference("")
        val latch = CountDownLatch(1)
        scenario!!.onActivity { activity ->
            (activity.window.decorView as android.view.ViewGroup).descendants.filterIsInstance<WebView>()
                .firstOrNull { it.url?.endsWith("/login") == true }?.evaluateJavascript(script) {
                    result.set(it.orEmpty()); latch.countDown()
                } ?: latch.countDown()
        }
        latch.await(1, TimeUnit.SECONDS)
        return result.get()
    }

    @Test fun p1LoginViewportFitsFixedPanelWithoutAnotherNavigation() {
        val loads = loginPageFixture()
        val fits = """(()=>{let b=document.getElementById('panel')?.getBoundingClientRect();
            return b?[b.top,b.bottom,b.left,b.right,innerWidth,innerHeight,b.top>=0&&b.bottom<=innerHeight&&b.left>=0&&b.right<=innerWidth]:null})()"""
        composeRule.waitUntil(10_000) { loginViewMetric(fits).startsWith("[") }
        val before = loginViewMetric(fits)
        Log.i("P1Fixture","LD003 before=$before")
        if (!before.endsWith("true]")) {
            composeRule.onNodeWithTag("login_fit_viewport").performClick()
            composeRule.waitUntil(4_000) { loginViewMetric(fits).endsWith("true]") }
        }
        Log.i("P1Fixture","LD003 after=" + loginViewMetric(fits))
        assertEquals(1, loads.get())
    }

    @Test fun p1LoginKeyboardAndFitKeepSamePage() {
        val loads = loginPageFixture()
        composeRule.waitUntil(8_000) { loginViewMetric("!!document.querySelector('input')") == "true" }
        scenario!!.onActivity { activity ->
            val loginView = (activity.window.decorView as android.view.ViewGroup).descendants
                .filterIsInstance<WebView>().first { it.url?.endsWith("/login") == true }
            loginView.requestFocus()
            loginView.evaluateJavascript("document.querySelector('input').focus()") {
                activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    ?.showSoftInput(loginView, 0)
            }
        }
        val hide = VerificationModalTestTags.HIDE_KEYBOARD_BUTTON
        composeRule.waitUntil(5_000) { composeRule.onAllNodesWithTag(hide).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithTag(hide).performClick()
        composeRule.waitUntil(5_000) { composeRule.onAllNodesWithTag("login_fit_viewport").fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithTag("login_fit_viewport").performClick()
        composeRule.waitUntil(4_000) { loginViewMetric("innerHeight >= 660 && innerWidth >= 360") == "true" }
        composeRule.onNodeWithTag("login_fit_viewport").performClick()
        composeRule.waitUntil(4_000) { loginViewMetric("innerHeight < 660") == "true" }
        assertEquals(1, loads.get())
    }

    @Test fun p1SlowPageProvidesChoiceWithoutReloading() {
        val release = CountDownLatch(1)
        val loads = loginPageFixture(release = release)
        try {
            composeRule.waitUntil(4_000) { loads.get() > 0 }
            composeRule.mainClock.advanceTimeBy(4_500)
            composeRule.waitForIdle()
            assertTrue(
                composeRule.onAllNodesWithText("正在加载登录页", substring = true).fetchSemanticsNodes().isEmpty()
            )
        } finally {
            release.countDown()
        }
        composeRule.waitUntil(7_000) { loginViewMetric("!!document.getElementById('panel')") == "true" }
        assertTrue(
            composeRule.onAllNodesWithText("正在加载登录页", substring = true).fetchSemanticsNodes().isEmpty()
        )
        assertEquals(1, loads.get())
    }

    @Test fun p1SlowLoginStaysInteractiveAndReportsPhases() {
        val start = android.os.SystemClock.elapsedRealtime()
        val loads = loginPageFixture(2_400)
        val opened = android.os.SystemClock.elapsedRealtime()
        composeRule.waitUntil(10_000) { loginViewMetric("!!document.getElementById('panel')") == "true" }
        val ready = android.os.SystemClock.elapsedRealtime()
        loginViewMetric("""history.replaceState({}, "", "/");document.cookie="_t=sim_login; Path=/; Secure";
            const node=document.createElement('script');node.type='application/json';node.id='data-preloaded';
            node.textContent='{"currentUser":{"id":81,"username":"window_user"}}';document.body.appendChild(node);true""")
        composeRule.waitUntil(10_000) { UserApiKeyAuthManager.currentUser?.username == "window_user" }
        val done = android.os.SystemClock.elapsedRealtime()
        Log.i("P1Fixture","LD005 launchMs=" + (opened-start) + " pageMs=" + (ready-opened) + " sessionMs=" + (done-ready))
        assertEquals(1, loads.get())
        val lines = LinDoDiagnosticLogger.snapshotEntries().filter { it.tag=="WebLogin" }.map { it.summary }
        assertTrue("Need page and session phases, no tokens", lines.any { "pageReadyMs=" in it && "sessionReadyMs=" in it } &&
            lines.none { "sim_login" in it })
    }

    @Test fun p1BrowserHandoffLeavesAlternativeLoginAvailable() = checkBrowserFallback(launchFails = false)
    @Test fun p1MissingBrowserLeavesAlternativeLoginAvailable() = checkBrowserFallback(launchFails = true)

    private fun openBrowserAuthorizationFromAccounts() {
        composeRule.onNodeWithText("我的").performTouchInput { click() }
        val list = composeRule.onAllNodes(hasScrollToNodeAction()).onLast()
        list.performScrollToNode(hasText("账号管理"))
        // Compose considers a row behind the floating dock visible. Move it clear
        // before the real tap, otherwise small screens can hit Publish instead.
        val row = composeRule.onNodeWithText("账号管理")
        val dy = row.fetchSemanticsNode().boundsInRoot.center.y - list.fetchSemanticsNode().boundsInRoot.center.y
        if (dy > 0f) list.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, dy) }
        row.performClick()
        composeRule.onNodeWithText("添加账号").performClick()
        composeRule.onNodeWithText("浏览器授权").performClick()
    }

    private fun checkBrowserFallback(launchFails: Boolean) {
        seedLoggedInPrefsAndCookies()
        val opens = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { _, req ->
            if (req.isForMainFrame) bridgeBootstrap200Resp() else jsonResp(200, "OK", "{}")
        }
        launchAndWaitReady()
        // A missing browser and an accepted Intent with no callback are different failures.
        scenario!!.onActivity {
            UserApiKeyAuthManager.openAuthTabLauncher = {
                opens.incrementAndGet()
                if (launchFails) throw android.content.ActivityNotFoundException()
            }
        }
        openBrowserAuthorizationFromAccounts()
        composeRule.waitUntil(10_000) { opens.get() == 1 }
        assertEquals("jedilus", UserApiKeyAuthManager.currentUser?.username)
        assertFalse(SavedAccounts.adding)
        composeRule.waitUntil(3_000) {
            composeRule.onAllNodesWithText("使用 Linuxdo 登录").fetchSemanticsNodes().isNotEmpty() &&
                composeRule.onAllNodesWithText("系统浏览器", substring = true).fetchSemanticsNodes().isNotEmpty()
        }
        assertEquals(1, opens.get())
        assertEquals(!launchFails, UserApiKeyAuthManager.pendingAuthorizationCreatedAt() > 0L)
        composeRule.onNodeWithText("使用 Linuxdo 登录").performClick()
        composeRule.waitUntil(8_000) { UserApiKeyAuthManager.pendingAuthorizationCreatedAt() == 0L }
        assertNull(UserApiKeyAuthManager.exportPendingPrivateKeyBase64())
    }

    @Test fun p1RefreshFailureVisibleWhileReadingBelowFirstScreen() {
        seedLoggedInPrefsAndCookies()
        val count = java.util.concurrent.atomic.AtomicInteger()
        val rows = (1..25).joinToString(",") { """{"id":$it,"title":"测试帖子第${it}条","posts_count":2,"posters":[]}""" }
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { _, req ->
            when {
                req.isForMainFrame -> bridgeBootstrap200Resp()
                req.url.path == "/latest.json" && count.incrementAndGet()==1 ->
                    jsonResp(200, "OK", """{"users":[],"topic_list":{"topics":[$rows]}}""")
                req.url.path == "/latest.json" -> jsonResp(502, "Bad Gateway", "{}")
                else -> jsonResp(200, "OK", "{}")
            }
        }
        launchAndWaitReady()
        composeRule.waitUntil(9_000) { composeRule.onAllNodesWithText("测试帖子第1条", substring=true).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onAllNodes(hasScrollToNodeAction()).onLast().performScrollToNode(hasText("测试帖子第19条", substring=true))
        repeat(3) {
            scenario!!.moveToState(androidx.lifecycle.Lifecycle.State.CREATED)
            scenario!!.moveToState(androidx.lifecycle.Lifecycle.State.RESUMED)
            composeRule.waitForIdle()
        }
        val previous = count.get()
        composeRule.onNodeWithTag("home_feed_refresh_btn").performClick()
        composeRule.waitUntil(6_000) { count.get() > previous }
        composeRule.waitUntil(6_000) { composeRule.onAllNodesWithText("刷新失败",substring=true).fetchSemanticsNodes().isNotEmpty() }
        assertTrue(composeRule.onAllNodesWithText("测试帖子第19条",substring=true).fetchSemanticsNodes().isNotEmpty())
        composeRule.mainClock.advanceTimeBy(3_500)
        val notice = "刷新失败，已保留原列表"
        composeRule.waitUntil(4_000) { composeRule.onAllNodesWithText(notice).fetchSemanticsNodes().isEmpty() }
        // Old errors must not reappear on every later scroll without a new refresh.
        composeRule.onAllNodes(hasScrollToNodeAction()).onLast().performScrollToNode(hasText("测试帖子第1条", substring=true))
        composeRule.waitForIdle()
        composeRule.onAllNodes(hasScrollToNodeAction()).onLast().performScrollToNode(hasText("测试帖子第19条", substring=true))
        composeRule.waitForIdle()
        assertTrue("Scrolling replayed the failure", composeRule.onAllNodesWithText(notice).fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun connectOpensOfficialWebPageAndClosesBackToEachEntry() {
        val documents = CopyOnWriteArrayList<Pair<MainActivity.WebViewHostRole, String>>()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host == "connect.linux.do" && req.isForMainFrame -> {
                    documents.add(role to req.url.toString())
                    htmlResp(200, "OK", "<html><title>Connect</title><body>Connect dashboard</body></html>")
                }
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", "{}")
            }
        }
        seedLoggedInPrefsAndCookies()
        launchAndWaitReady()
        val url = "https://connect.linux.do/"
        val entries = listOf("发现" to "Connect 中心", "我的" to "Connect")
        for ((index, entry) in entries.withIndex()) {
            val (tab, label) = entry
            composeRule.onAllNodesWithText(tab).onLast().performTouchInput { click() }
            if (tab == "我的") {
                composeRule.onAllNodes(hasScrollToIndexAction()).onLast().performScrollToIndex(0)
            } else {
                composeRule.onAllNodes(hasScrollToNodeAction()).onLast().performScrollToNode(hasText(label))
            }
            composeRule.onNodeWithText(label).performClick()
            composeRule.waitUntil(15_000) {
                var pageReady = false
                scenario!!.onActivity { activity ->
                    pageReady = (activity.window.decorView as android.view.ViewGroup).descendants
                        .filterIsInstance<WebView>().any { it.isShown && it.url == url && it.title == "Connect" }
                }
                pageReady
            }
            assertEquals(List(index + 1) { MainActivity.WebViewHostRole.INTERACTIVE_MODAL to url }, documents.toList())
            if (index == 0) composeRule.onNodeWithTag(VerificationModalTestTags.CLOSE_BUTTON).performClick()
            else scenario!!.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitUntil(5_000) {
                composeRule.onAllNodesWithTag(VerificationModalTestTags.CLOSE_BUTTON).fetchSemanticsNodes().isEmpty() &&
                    composeRule.onAllNodesWithText(label).fetchSemanticsNodes().isNotEmpty()
            }
        }
    }

    @Test
    fun replyTraceReportsTheProfileOfTheDispatchedViewAfterReplacement() {
        org.junit.Assume.assumeTrue(MainActivity.isMultiProfileSupported())
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val name = "lindo_test_reply_trace"
        val url = "https://linux.do/posts.json"
        val trace = ReplySessionTrace()
        instrumentation.runOnMainSync {
            val modal = android.webkit.WebView(instrumentation.targetContext)
            val replacement = android.webkit.WebView(instrumentation.targetContext)
            try {
                androidx.webkit.WebViewCompat.setProfile(replacement, name)
                val first = androidx.webkit.WebViewCompat.getProfile(modal).cookieManager
                val second = androidx.webkit.WebViewCompat.getProfile(replacement).cookieManager
                first.setCookie(url, "_forum_session=fixture_one; Path=/posts.json; Secure; HttpOnly")
                second.setCookie(url, "_forum_session=fixture_two; Path=/posts.json; Secure; HttpOnly")
                first.flush()
                second.flush()
                trace.windowCompleted(71L, modal)
                val beforeQueue = trace.prepareReply(modal)!!
                trace.beforeDispatch(replacement, beforeQueue, trace.readCookies(beforeQueue), "fixture", 2L)
                val event = LinDoDiagnosticLogger.snapshotEntries().first {
                    it.tag == "ReplySession" && "Before reply (window=71, request=fixture," in it.summary
                }.summary
                assertTrue(event, "profile=$name," in event && "_forum_sessionState=changed" in event)
                assertFalse(event.contains("fixture_one") || event.contains("fixture_two"))
            } finally {
                // Chromium keeps a used profile alive until process exit. Reuse its fixture name and clear the test cookie.
                for (view in listOf(modal, replacement)) {
                    val manager = androidx.webkit.WebViewCompat.getProfile(view).cookieManager
                    manager.setCookie(url, "_forum_session=; Path=/posts.json; Max-Age=0; Secure; HttpOnly")
                    manager.flush()
                }
                modal.destroy()
                replacement.destroy()
            }
        }
    }

    @Test
    fun replyAfterRuntimeCookieExpiryUsesSiteResultAndHonorsItsWait() {
        seedLoggedInPrefsAndCookies()
        val posts = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { _, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                req.url.path == "/posts.json" && req.method == "POST" -> when (posts.incrementAndGet()) {
                    1 -> jsonResp(200, "OK", """{"id":701,"post_number":3,"cooked":"<p>accepted</p>"}""")
                    2 -> jsonResp(200, "OK", """{"id":702,"post_number":4,"cooked":"<p>accepted</p>"}""")
                    else -> htmlResp(429, "Too Many Requests", "<html>wait</html>",
                        mapOf("cf-mitigated" to "challenge", "Retry-After" to "60"))
                }
                req.url.path == "/session/csrf.json" -> jsonResp(200, "OK", """{"csrf":"local-test-csrf"}""")
                req.url.path == "/session/current.json" -> jsonResp(200, "OK", """{"current_user":{"id":42,"username":"jedilus"}}""")
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", """{}""")
            }
        }
        launchAndWaitReady()
        val coord = NetworkPolicyEngine.verifyCoordinator
        val round = coord.recordManualVerifyCompleted()
        coord.recordIneffectiveClearance(round)
        val cm = MainActivity.currentWebViewCookieManager()
        fun setTestCookie(spec: String) {
            val done = CountDownLatch(1)
            mainHandler.post { cm.setCookie("https://linux.do", spec) { done.countDown() } }
            assertTrue(done.await(5, TimeUnit.SECONDS))
        }
        setTestCookie("_rt=fixture_runtime; Path=/; Secure; HttpOnly")
        // Host-only and domain-scoped login cookies coexist until the normal preparation step.
        setTestCookie("_t=sim_session_t_token; Path=/; Secure; HttpOnly")
        assertTrue(cm.getCookie("https://linux.do").split(';').count { it.trim().startsWith("_t=") } >= 2)
        executeViaBridgeSync("https://linux.do/site.json")
        assertTrue(cm.getCookie("https://linux.do").contains("_rt=fixture_runtime"))
        fun replyId(text: String): Int {
            val result = kotlinx.coroutines.runBlocking { LinuxDoRepository.createPost(1003, text) }
            return (result as PostSubmission.Published).value.id
        }
        assertEquals(701, replyId("第一条回复"))
        setTestCookie("_rt=fixture_runtime; Max-Age=1; Path=/; Secure; HttpOnly")
        composeRule.waitUntil(timeoutMillis = 10_000L) {
            !cm.getCookie("https://linux.do").contains("_rt=fixture_runtime")
        }
        assertEquals(702, replyId("第二条回复"))
        assertEquals(2, posts.get())
        val logs = LinDoDiagnosticLogger.snapshotEntries()
        val observations = logs.filter { it.tag == "RuntimeCookie" }.map { it.summary }
        assertTrue(observations.joinToString("\n"), observations.any { "present=false" in it && "previousPresent=true" in it })
        assertTrue(logs.any { it.tag == "PostSubmit" && "targetDispatched=true, source=target, status=200" in it.summary })
        val error = runCatching { replyId("已被站点限流的回复") }.exceptionOrNull() as ApiReadException
        assertEquals(ApiFailureKind.RateLimited, error.kind)
        assertEquals("站点安全检查返回 HTTP 429，请稍后再试", error.message)
        assertEquals(3, posts.get())
        assertTrue(LinDoDiagnosticLogger.snapshotEntries().any { it.tag == "PostSubmit" &&
            "targetDispatched=true, source=target, status=429, effectiveRetryAfter=60" in it.summary })
        assertTrue(LinuxDoRepository.serverRateLimitUntilMs.value - System.currentTimeMillis() in 55_000L..60_000L)
    }

    @Test
    fun s5_backgroundTimings403Storm_neverTriggersVerifyOrModal() {
        seedLoggedInPrefsAndCookies(initialCf = "sim_cf_s5_healthy")
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            val host = req.url?.host.orEmpty()
            val path = req.url?.path.orEmpty()
            val method = req.method.orEmpty().uppercase()
            val liveCf = readLiveCfClearance()
            hits.add(InterceptedHit(role, method, path, req.url.toString(), liveCf, req.isForMainFrame))
            if (!host.equals("linux.do", ignoreCase = true)) return@WebViewTestInterceptor empty204()
            when {
                path == "/about" -> bridgeBootstrap200Resp()
                path == "/session/csrf.json" -> jsonResp(200, "OK", """{"csrf":"sim_csrf_s5"}""")
                path == "/site.json" -> jsonResp(200, "OK", """{"categories":[]}""")
                path == "/session/current.json" -> jsonResp(200, "OK", """{"current_user":{"id":42,"username":"jedilus","name":"jedilus","trust_level":3}}""")
                path == "/notifications.json" -> jsonResp(200, "OK", """{"notifications":[]}""")
                path == "/latest.json" -> jsonResp(200, "OK", """{"topic_list":{"topics":[]}}""")
                path.startsWith("/message-bus/") -> jsonResp(404, "Not Found", "Not Found.")
                path.contains("/topics/timings") -> challengeResp(403)
                else -> jsonResp(200, "OK", "{}")
            }
        }

        launchAndWaitReady()
        LinDoDiagnosticLogger.clearAllLogs()
        CfClearanceAuthority.selectWinner(listOf("sim_cf_s5_healthy"), verified = true)

        val modalBefore = MainActivity.currentModalSessionNonceForTest()
        repeat(5) {
            executeViaBridgeSync(
                url = "https://linux.do/topics/timings",
                method = "POST",
                formParams = mapOf("topic_id" to "1", "topic_time" to "1000"),
                headers = mapOf("Discourse-Background" to "true")
            )
        }
        val fgRes = executeViaBridgeSync("https://linux.do/latest.json?no_definitions=true")
        assertEquals(200, fgRes?.first)
        assertEquals(0, countVerifyCompletions())
        assertFalse(NetworkPolicyEngine.verifyCoordinator.isInCooldown())
        assertEquals("Background timings 403 must never open verify modal", modalBefore, MainActivity.currentModalSessionNonceForTest())
        assertTrue("Healthy cf_clearance must remain intact", CfClearanceAuthority.hasHealthyIncumbent())
    }


    @Test
    fun browserOtpWaitsForUserInOneVisibleWindow() = confirmVisibleOtp(qr = false)

    @Test
    fun qrLoginRevokesOnlyItsKeyAfterVisibleConfirmation() = confirmVisibleOtp(qr = true)

    private fun confirmVisibleOtp(qr: Boolean) {
        val revocations = CopyOnWriteArrayList<String?>()
        val documentLoads = java.util.concurrent.atomic.AtomicInteger()
        val confirmed = AtomicBoolean()
        val backgroundOtp = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                req.url.path == "/session/otp/fixture" -> {
                    if (role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.isForMainFrame) documentLoads.incrementAndGet()
                    else backgroundOtp.incrementAndGet()
                    htmlResp(200, "OK", """<button id="accept" onclick="this.disabled=true; location.href='/confirmed'">确认</button>""")
                }
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.url.path == "/confirmed" -> {
                    confirmed.set(true)
                    htmlResp(200, "OK", """<script>document.cookie="_t=fixture_login; Path=/; Secure"</script><script id="data-preloaded" type="application/json">{"currentUser":{"id":81,"username":"window_user"}}</script>""")
                }
                req.url.path == "/user-api-key/revoke.json" && req.method == "POST" -> {
                    revocations.add(req.requestHeaders.entries.find { it.key.equals("User-Api-Key", true) }?.value)
                    jsonResp(200, "OK", "{}")
                }
                req.url.path == "/session/csrf.json" -> jsonResp(200, "OK", """{"csrf":"fixture"}""")
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", "{}")
            }
        }
        launchAndWaitReady()
        scenario!!.onActivity { UserApiKeyAuthManager.logout() }
        scenario!!.onActivity {
            if (qr) QrLoginManager.acceptScannedQrPayload(QrLoginManager.encodePayload("fixture-key", "fixture", "window_user")).getOrThrow()
            else UserApiKeyAuthManager.acceptExternalOtpLogin("fixture")
        }
        composeRule.waitUntil(15_000) { documentLoads.get() == 1 }
        if (qr) scenario!!.onActivity {
            QrLoginManager.acceptScannedQrPayload(QrLoginManager.encodePayload("fixture-key", "fixture", "window_user")).getOrThrow()
        }
        composeRule.waitUntil(15_000) {
            if (!confirmed.get()) scenario!!.onActivity { activity ->
                (activity.window.decorView as android.view.ViewGroup).descendants
                    .filterIsInstance<WebView>().firstOrNull { it.url?.endsWith("/session/otp/fixture") == true }
                    ?.evaluateJavascript("document.querySelector('#accept:not(:disabled)')?.click()", null)
            }
            confirmed.get()
        }
        composeRule.waitUntil(15_000) { UserApiKeyAuthManager.currentUser?.username == "window_user" }
        composeRule.waitUntil(5_000) {
            composeRule.onAllNodesWithTag("auth_completion_loading").fetchSemanticsNodes().isEmpty() &&
                composeRule.onAllNodesWithTag("home_top_glass_bar").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("发现").performTouchInput { click() }
        composeRule.onNodeWithTag("discover_hot_topics_section").assertExists()
        if (qr) composeRule.waitUntil(10_000) { revocations.isNotEmpty() }
        assertEquals(if (qr) listOf("fixture-key") else emptyList<String>(), revocations.toList())
        assertEquals(1, documentLoads.get())
        assertEquals(0, backgroundOtp.get())
    }

    @Test
    fun addingFromBrowserKeepsCurrentAccountUntilAuthorizationAndRestoresItOnCancel() {
        seedLoggedInPrefsAndCookies()
        val opened = AtomicBoolean()
        val confirmation = AtomicBoolean()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.isForMainFrame -> {
                    if (req.url.path == "/session/otp/second") confirmation.set(true)
                    htmlResp(200, "OK", "<p>等待确认</p>")
                }
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", "{}")
            }
        }
        launchAndWaitReady()
        scenario!!.onActivity { UserApiKeyAuthManager.openAuthTabLauncher = { opened.set(true) } }
        openBrowserAuthorizationFromAccounts()
        composeRule.waitUntil(10_000) { opened.get() }
        assertEquals("jedilus", UserApiKeyAuthManager.currentUser?.username)
        assertFalse(SavedAccounts.adding)
        assertFalse(confirmation.get())
        scenario!!.onActivity { UserApiKeyAuthManager.acceptExternalOtpLogin("second") }
        composeRule.waitUntil(15_000) { confirmation.get() }
        assertTrue(SavedAccounts.adding)
        composeRule.onNodeWithTag(VerificationModalTestTags.CLOSE_BUTTON).performClick()
        composeRule.waitUntil(15_000) { !SavedAccounts.adding && UserApiKeyAuthManager.currentUser?.username == "jedilus" }
        scenario!!.onActivity {
            val cookies = MainActivity.currentWebViewCookieManager().getCookie("https://linux.do").orEmpty()
            assertTrue("_t=sim_session_t_token" in cookies)
        }
    }

    @Test
    fun cancellingBrowserConfirmationLeavesLoginUsableInTheForeground() {
        val confirmationLoaded = AtomicBoolean()
        val loginLoaded = AtomicBoolean()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            if (req.url.host == "linux.do" && req.isForMainFrame) {
                if (role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL) {
                    when (req.url.path) {
                        "/session/otp/cancel-fixture" -> confirmationLoaded.set(true)
                        "/login" -> loginLoaded.set(true)
                    }
                }
                htmlResp(200, "OK", "<p>等待用户登录</p>")
            } else empty204()
        }
        launchAndWaitReady()
        scenario!!.onActivity { UserApiKeyAuthManager.logout() }
        scenario!!.onActivity { UserApiKeyAuthManager.acceptExternalOtpLogin("cancel-fixture") }
        composeRule.waitUntil(15_000) { confirmationLoaded.get() }
        composeRule.onNodeWithTag(VerificationModalTestTags.CLOSE_BUTTON).performTouchInput { click() }
        composeRule.waitUntil(5_000) {
            composeRule.onAllNodesWithTag(VerificationModalTestTags.CLOSE_BUTTON).fetchSemanticsNodes().isEmpty() &&
                composeRule.onAllNodesWithTag("auth_completion_loading").fetchSemanticsNodes().isEmpty()
        }
        assertFalse(UserApiKeyAuthManager.isAuthorized())
        composeRule.onNodeWithText("使用 Linuxdo 登录").performTouchInput { click() }
        composeRule.waitUntil(5_000) { loginLoaded.get() }
    }

    @Test
    fun coldStartWaitsForHomeBeforeDispatchingBackgroundNotificationsAndChat() {
        seedLoggedInPrefsAndCookies()
        val homeDispatched = AtomicBoolean()
        val backgroundRequests = java.util.concurrent.atomic.AtomicInteger()
        val releaseHome = CountDownLatch(1)
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { _, request ->
            when {
                request.url.host != "linux.do" -> empty204()
                request.isForMainFrame -> bridgeBootstrap200Resp()
                request.url.path == "/latest.json" -> {
                    homeDispatched.set(true)
                    releaseHome.await(8, TimeUnit.SECONDS)
                    jsonResp(200, "OK", """{"users":[],"topic_list":{"topics":[]}}""")
                }
                request.url.path == "/notifications.json" || request.url.path == "/chat/api/me/channels" -> {
                    backgroundRequests.incrementAndGet()
                    jsonResp(200, "OK", """{"notifications":[],"channels":[]}""")
                }
                else -> jsonResp(200, "OK", "{}")
            }
        }
        try {
            launchAndWaitReady()
            composeRule.waitUntil(5_000) { homeDispatched.get() }
            val waitUntil = android.os.SystemClock.elapsedRealtime() + 1_500
            composeRule.waitUntil(5_000) { android.os.SystemClock.elapsedRealtime() >= waitUntil }
            assertEquals(0, backgroundRequests.get())
        } finally {
            releaseHome.countDown()
        }
        composeRule.waitUntil(10_000) { backgroundRequests.get() > 0 }
        assertFalse(NetworkRecoveryPolicy.androidVerifying)
    }

    @Test
    fun challenge429StopsAdditionalBusinessReadsDuringTheLocalBackoff() {
        seedLoggedInPrefsAndCookies()
        val requests = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { _, request ->
            when {
                request.url.host != "linux.do" -> empty204()
                request.isForMainFrame -> bridgeBootstrap200Resp()
                request.url.path == "/issue9-cooldown.json" -> {
                    requests.incrementAndGet()
                    htmlResp(429, "Too Many Requests", "<title>Just a moment...</title>", mapOf("cf-mitigated" to "challenge"))
                }
                else -> jsonResp(200, "OK", """{"users":[],"topic_list":{"topics":[]},"notifications":[]}""")
            }
        }
        launchAndWaitReady()
        fun readFixture() = kotlinx.coroutines.runBlocking {
            runCatching { LinuxDoRepository.fetchTopicsPage("/issue9-cooldown.json", categoryId = null, page = 0) }
        }
        val challenge = readFixture().exceptionOrNull() as ApiReadException
        assertTrue(challenge.isChallenge429)
        assertTrue(LinuxDoRepository.isRateLimitedNow())
        val paused = readFixture().exceptionOrNull() as ApiReadException
        assertTrue("Early retry must retain the manual verification action", paused.isChallenge429)
        assertEquals(challenge.message, paused.message)
        assertEquals("The second read must not reach WebView while cooling down", 1, requests.get())
        assertTrue(NetworkPolicyEngine.verifyAttentionNeeded)
        assertFalse(NetworkRecoveryPolicy.androidVerifying)
    }

    @Test
    fun notificationAuthFailurePausesRestoringTheRejectedBrowserSnapshot() {
        seedLoggedInPrefsAndCookies()
        val samples = java.util.concurrent.ConcurrentLinkedQueue<Boolean>()
        val notificationCalls = java.util.concurrent.atomic.AtomicInteger()
        val modalLoads = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, request ->
            when {
                request.url.host != "linux.do" -> empty204()
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL -> {
                    modalLoads.incrementAndGet()
                    bridgeBootstrap200Resp()
                }
                request.isForMainFrame -> bridgeBootstrap200Resp()
                request.url.path == "/notifications.json" && request.url.getQueryParameter("fixture") == "auth" -> {
                    if (notificationCalls.incrementAndGet() == 1) {
                        jsonResp(200, "OK", """{"notifications":[]}""")
                    } else {
                        jsonResp(403, "Forbidden", """{"error_type":"not_logged_in","errors":["Sign in required"]}""")
                    }
                }
                request.url.path == "/session/current.json" && request.url.getQueryParameter("fixture") == "auth" -> {
                    samples.add(CookieManager.getInstance().getCookie("https://linux.do").orEmpty().contains("_t=sim_session_t_token"))
                    jsonResp(404, "Not Found", "")
                }
                else -> jsonResp(200, "OK", "{}")
            }
        }
        launchAndWaitReady()
        val notifications = "https://linux.do/notifications.json?fixture=auth"
        assertEquals(200, executeViaBridgeSync(notifications)?.first)
        assertEquals(403, executeViaBridgeSync(notifications)?.first)
        val removed = CountDownLatch(1)
        mainHandler.post {
            val cm = CookieManager.getInstance()
            cm.setCookie("https://linux.do", "_t=; Domain=.linux.do; Path=/; Max-Age=0; Secure; HttpOnly") {
                cm.setCookie("https://linux.do", "_t=; Path=/; Max-Age=0; Secure; HttpOnly") {
                    cm.flush()
                    removed.countDown()
                }
            }
        }
        assertTrue(removed.await(5, TimeUnit.SECONDS))
        assertEquals(404, executeViaBridgeSync("https://linux.do/session/current.json?fixture=auth")?.first)
        assertEquals(listOf(false), samples.toList())
        assertEquals(0, modalLoads.get())
        assertFalse(NetworkRecoveryPolicy.androidVerifying)
    }

    @Test
    fun foregroundTopicChallengeRequiresExplicitVerificationAndRespectsDismissal() {
        seedLoggedInPrefsAndCookies()
        val url = "https://linux.do/t/712345.json"
        val challenged = AtomicBoolean()
        val modalRequests = java.util.concurrent.atomic.AtomicInteger()
        MainActivity.webViewTestInterceptor = MainActivity.WebViewTestInterceptor { role, req ->
            when {
                req.url.host != "linux.do" -> empty204()
                role == MainActivity.WebViewHostRole.INTERACTIVE_MODAL && req.isForMainFrame -> {
                    modalRequests.incrementAndGet()
                    htmlResp(403, "Forbidden", "<title>Just a moment</title>", mapOf("cf-mitigated" to "challenge"))
                }
                req.url.path == "/t/712345.json" && challenged.get() ->
                    htmlResp(403, "Forbidden", "Verification required", mapOf("cf-mitigated" to "challenge"))
                req.url.path == "/t/712345.json" -> jsonResp(403, "Forbidden", """{"errors":["Access denied"]}""")
                req.url.path == "/t/712346.json" ->
                    htmlResp(429, "Too Many Requests", "Rate limited", mapOf("cf-mitigated" to "challenge"))
                req.isForMainFrame -> bridgeBootstrap200Resp()
                else -> jsonResp(200, "OK", "{}")
            }
        }
        launchAndWaitReady()
        assertEquals(403, executeViaBridgeSync(url)?.first)
        assertEquals(429, executeViaBridgeSync("https://linux.do/t/712346.json")?.first)
        assertEquals(0, modalRequests.get())
        challenged.set(true)
        assertEquals(403, executeViaBridgeSync(url)?.first)
        composeRule.waitUntil(10_000) { NetworkPolicyEngine.verifyAttentionNeeded }
        assertEquals(0, modalRequests.get())
        composeRule.onNodeWithTag("verify_attention").performTouchInput { click() }
        composeRule.waitUntil(10_000) { modalRequests.get() == 1 && NetworkRecoveryPolicy.androidVerifying }
        composeRule.onNodeWithTag(VerificationModalTestTags.CLOSE_BUTTON).performClick()
        composeRule.waitUntil(10_000) { !NetworkRecoveryPolicy.androidVerifying && !NetworkPolicyEngine.verifyCoordinator.isActive() }
        assertTrue(NetworkPolicyEngine.isProactiveVerifySnoozed())
        assertEquals(403, executeViaBridgeSync(url)?.first)
        assertEquals(1, modalRequests.get())
        assertTrue(NetworkPolicyEngine.verifyAttentionNeeded)
    }

    @Test
    fun level1BrowserEnvironmentResetPreservesAuthTokenAndWipesCloudflareCookies() {
        seedLoggedInPrefsAndCookies(initialCf = "stale_env_cf_token")
        val seededBm = CountDownLatch(1)
        mainHandler.post {
            val cm = CookieManager.getInstance()
            cm.setCookie("https://linux.do", "__cf_bm=stale_bm_token; Domain=.linux.do; Path=/; Secure; SameSite=None") {
                cm.flush()
                seededBm.countDown()
            }
        }
        assertTrue(seededBm.await(5, TimeUnit.SECONDS))
        launchAndWaitReady()

        val resetOk = AtomicBoolean(false)
        val done = CountDownLatch(1)
        scenario!!.onActivity { activity ->
            CoroutineScope(Dispatchers.Main).launch {
                val ok = BrowserEnvironmentReset.resetInPlace(
                    activity = activity,
                    reason = "instrumented_test",
                    manual = true,
                    useAccountGate = true
                )
                resetOk.set(ok)
                done.countDown()
            }
        }
        assertTrue(done.await(15, TimeUnit.SECONDS))
        assertTrue(resetOk.get())

        val afterCookies = AtomicReference<String>()
        val readDone = CountDownLatch(1)
        mainHandler.post {
            afterCookies.set(MainActivity.currentWebViewCookieManager().getCookie("https://linux.do").orEmpty())
            readDone.countDown()
        }
        assertTrue(readDone.await(5, TimeUnit.SECONDS))
        assertTrue("Level-1 reset must preserve _t auth cookie", "_t=sim_session_t_token" in afterCookies.get())
        assertFalse("Level-1 reset must wipe cf_clearance", "stale_env_cf_token" in afterCookies.get())
        assertFalse("Level-1 reset must wipe __cf_bm", "stale_bm_token" in afterCookies.get())
        assertTrue(
            LinDoDiagnosticLogger.snapshotEntries().any {
                it.tag == "BrowserEnv" && "Level-1 in-place reset completed" in it.summary && "tRestored=true" in it.summary
            }
        )
    }
}
