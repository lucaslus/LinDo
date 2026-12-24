// @contract
// Owned state:    none (MainActivity extension functions / modal composable; state remains on MainActivity)
// Inputs/Events:  installBinaryBridgeHelperJs, fetchBinaryViaWebViewBridge, isChallengeResponse, executeHttpViaRustBridgeEngine
// Forbidden:      changing lock/mutex acquisition order or lifecycle callback sequence
// Log tag:        [webview.host]
// Targeted test:  node scripts/test-android-webview-bridge.mjs

package do_.linux.lindo

import do_.linux.lindo.ui.PlatformSessionRecovery
import coil3.disk.directory
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.network.AccountSessionGate

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceError
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.compose.BackHandler
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import do_.linux.lindo.core.network.AndroidVerificationEnginePolicy
import do_.linux.lindo.core.network.AuthenticatedUserProfile
import do_.linux.lindo.core.network.CF_MITIGATED_CHALLENGE_PREFIX
import do_.linux.lindo.core.network.CfClearanceAuthority
import do_.linux.lindo.core.network.CookieSentinel
import do_.linux.lindo.core.network.ForegroundChallenge429Action
import do_.linux.lindo.core.network.NetworkPolicyEngine
import do_.linux.lindo.core.network.VerifyPresentation
import do_.linux.lindo.core.network.WebPagePurpose
import do_.linux.lindo.core.network.isCompactBrowseWebUrl
import do_.linux.lindo.core.network.webPagePurpose
import do_.linux.lindo.core.network.webPageToolbarLabel
import do_.linux.lindo.core.network.NetworkRecoveryPolicy
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.network.PlatformMediaPicker
import do_.linux.lindo.core.network.QrLoginManager
import do_.linux.lindo.core.network.UserApiKeyAuthManager
import do_.linux.lindo.core.network.accountCookieSnapshot
import do_.linux.lindo.core.network.sanitizeAndroidWebViewUserAgent
import do_.linux.lindo.ui.PlatformQrScanner
import do_.linux.lindo.core.site.LinuxDoSiteRules
import do_.linux.lindo.ui.AppAppearance
import do_.linux.lindo.ui.BrandThemeOption
import do_.linux.lindo.ui.LinDoIconBackground
import do_.linux.lindo.ui.BackNavigationBridge
import do_.linux.lindo.ui.LinDoReadRegressionPreview
import do_.linux.lindo.ui.LinDoApp
import do_.linux.lindo.ui.GuestStartup
import do_.linux.lindo.ui.GuestChoice
import do_.linux.lindo.ui.RecentSearches
import do_.linux.lindo.ui.AppLibrary
import do_.linux.lindo.ui.CommunityCustomization
import do_.linux.lindo.ui.CustomizationPreferences
import do_.linux.lindo.ui.DiscoverSection
import do_.linux.lindo.ui.LinDoBrandWordmark
import do_.linux.lindo.ui.LinDoMascotLoginTransitionView
import do_.linux.lindo.ui.LinDoLoadingIndicator
import do_.linux.lindo.ui.LinDoMascotGallery
import do_.linux.lindo.ui.LinDoMascotState
import do_.linux.lindo.ui.LinDoStatePanel
import do_.linux.lindo.ui.LocalLinDoDarkTheme
import do_.linux.lindo.ui.LocalPalette
import do_.linux.lindo.ui.LinDoWelcomeScreen
import do_.linux.lindo.ui.VerificationModalScaffold
import do_.linux.lindo.ui.WebModalInlineBanner
import do_.linux.lindo.ui.buildLinDoPalette
import do_.linux.lindo.ui.verificationModalSurfaceColor
import do_.linux.lindo.core.connect.ScreenTrackEngine
import do_.linux.lindo.core.connect.UserPresenceService
import do_.linux.lindo.core.copy.DebugPreviewScene
import do_.linux.lindo.core.copy.LinDoAuthCopy
import do_.linux.lindo.core.copy.LinDoCommonCopy
import do_.linux.lindo.core.copy.LinDoMessagesCopy
import do_.linux.lindo.core.copy.LinDoNetworkCopy
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import do_.linux.lindo.core.update.AppUpdateManager
import do_.linux.lindo.ui.PlatformWebLoginHost
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import org.json.JSONArray
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.cancel


internal val installBinaryBridgeHelperJs = """
    if (typeof window.__lindoFetchBinary !== 'function') {
        window.__lindoActiveBinary = window.__lindoActiveBinary || {};
        window.__lindoCancelBinary = window.__lindoCancelBinary || function(id) {
            const fn = window.__lindoActiveBinary && window.__lindoActiveBinary[id];
            if (fn) {
                delete window.__lindoActiveBinary[id];
                try { fn(); } catch (_) {}
            }
        };
        window.__lindoFetchBinary = async function(reqId, targetUrl, forceCache, skipRetry, maxBytes) {
            let cancelled = false;
            let activeCtrl = null;
            window.__lindoActiveBinary[reqId] = function() {
                cancelled = true;
                if (activeCtrl) {
                    try { activeCtrl.abort(); } catch (_) {}
                }
            };
            function reportBin(status, ct, b64) {
                if (cancelled) return;
                window.LinDoJsBridge.onBinaryResult(reqId, status, ct || '', b64 || '');
            }
            try {
                let isSameOrigin = true;
                try {
                    isSameOrigin = new URL(targetUrl, window.location.origin).origin === window.location.origin;
                } catch (_) {}
                const maxAttempts = skipRetry ? 1 : 2;
                // Preserve the original 8.5 s first attempt. A retry shares the 12.5 s
                // native deadline, including backoff, with headroom for serialization.
                const deadline = performance.now() + 12000;
                const cacheMode = forceCache ? 'force-cache' : 'default';
                let resp = null;
                let ct = 'image/png';
                let buf = null;
                for (let attempt = 0; attempt < maxAttempts; attempt++) {
                    if (cancelled) return;
                    const remaining = deadline - performance.now();
                    if (remaining <= 0) break;
                    const attemptCtrl = new AbortController();
                    activeCtrl = attemptCtrl;
                    // 超时覆盖 headers + arrayBuffer() 全过程，防止慢图卡死在响应体流式读取阶段并长期占死 Chromium 同源连接
                    const attemptTimer = setTimeout(() => {
                        try { attemptCtrl.abort(); } catch (_) {}
                    }, Math.min(8500, remaining));
                    try {
                        const credMode = isSameOrigin ? 'same-origin' : 'omit';
                        const binOpts = {
                            method: 'GET',
                            credentials: credMode,
                            cache: cacheMode,
                            referrerPolicy: 'strict-origin-when-cross-origin',
                            signal: attemptCtrl.signal
                        };
                        if (isSameOrigin && window.location.origin === 'https://linux.do') {
                            binOpts.referrer = 'https://linux.do/';
                        }
                        resp = await fetch(targetUrl, binOpts);
                        if (!resp) continue;
                        if (resp.headers?.get('cf-mitigated') === 'challenge') {
                            const ra = resp.headers?.get('Retry-After') || '';
                            reportBin(resp.ok ? 415 : resp.status, '__lindo_chl__|' + ra, '');
                            return;
                        }
                        if (!resp.ok) {
                            const ra = resp.headers?.get('Retry-After') || '';
                            const errCt = (resp.headers?.get('Content-Type') || '').toLowerCase();
                            if (ra || errCt.includes('text/html') ||
                                ![502, 503, 504].includes(resp.status) || attempt + 1 >= maxAttempts) {
                                const metaTag = resp.status === 429
                                    ? ('__lindo_429__|' + ra)
                                    : (errCt.includes('text/html') && [403, 429, 503].includes(resp.status) ? ('__lindo_chl__|' + ra) : '');
                                reportBin(resp.status, metaTag, '');
                                return;
                            }
                            await new Promise(r => setTimeout(r, 200));
                            continue;
                        }
                        ct = (resp.headers.get('Content-Type') || 'image/png').toLowerCase();
                        if (ct.includes('text/html')) {
                            const htmlFailStatus = resp.status >= 400 ? resp.status : 415;
                            reportBin(htmlFailStatus, ct, '');
                            return;
                        }
                        const clHeader = parseInt(resp.headers.get('Content-Length') || '0', 10);
                        if (!isNaN(clHeader) && clHeader > maxBytes) {
                            reportBin(-2, ct, '');
                            return;
                        }
                        buf = await resp.arrayBuffer();
                        break;
                    } catch (e) {
                        buf = null;
                        if (cancelled || attempt + 1 >= maxAttempts) throw e;
                    } finally {
                        clearTimeout(attemptTimer);
                        if (activeCtrl === attemptCtrl) activeCtrl = null;
                    }
                    await new Promise(r => setTimeout(r, 200));
                }
                if (!resp || !resp.ok || !buf) {
                    reportBin(resp ? resp.status : 0, '', '');
                    return;
                }
                if (buf.byteLength > maxBytes) {
                    reportBin(-2, ct, '');
                    return;
                }
                const bytes = new Uint8Array(buf);
                const chunkSize = 0x6000;
                const parts = [];
                for (let i = 0; i < bytes.length; i += chunkSize) {
                    parts.push(String.fromCharCode.apply(null, bytes.subarray(i, i + chunkSize)));
                }
                const b64 = btoa(parts.join(''));
                reportBin(resp.status, ct, b64);
            } catch (err) {
                reportBin(0, '', '');
            } finally {
                if (window.__lindoActiveBinary) {
                    delete window.__lindoActiveBinary[reqId];
                }
            }
        };
    }
""".trimIndent()

internal suspend fun MainActivity.fetchBinaryViaWebViewBridge(
    url: String
): UserApiKeyAuthManager.BinaryHttpPayload? {
    if (LinuxDoRepository.shouldPauseForSiteVerification(url) ||
        LinuxDoRepository.isRateLimitedNow() ||
        LinuxDoRepository.isBackgroundChallengeCooldownActive() ||
        do_.linux.lindo.core.network.NetworkPolicyEngine.isMediaInCooldown()
    ) {
        return null
    }
    if (androidLindoWebViewHost.isRegistered() &&
        (androidLindoWebViewHost.bridgeModalVisible || androidLindoWebViewHost.modalVisible)
    ) {
        return null
    }
    if (pendingTransportRecycleOnNextUse && !isFinishing && !isDestroyed) {
        val recycleGen = apiWebViewGeneration
        val recycleReason = pendingTransportRecycleReason
        do_.linux.lindo.ech.EchGatewayManager.awaitReconcileAndProxyReady()
        rebuildApiWebView(reason = recycleReason, force = true, expectedGeneration = recycleGen)
    }
    if (apiWebView == null && !isFinishing && !isDestroyed) {
        withContext(Dispatchers.Main) {
            if (apiWebView == null && !isFinishing && !isDestroyed) {
                initPersistentApiWebView()
            }
        }
    }
    if (apiWebView == null) return null
    val preBinWaitGen = apiWebViewGeneration
    val isReady = withTimeoutOrNull(8_000L) { apiWebViewReady.await() }
    if (isReady != true || !apiWebViewOriginHealthy) {
        // C1/C3: When unified Rust BridgeEngine owns the single apiWebView, never destroy apiWebView
        // from image fetch; if idle-parked on about:blank (and Rust isn't busy), wake `/__lindo_bridge__` in-place.
        if (androidLindoWebViewHost.isRegistered()) {
            if (!ensureBridgeOriginDocumentInPlace()) return null
        } else {
            if (!UserPresenceService.isForeground) return null
            val recovered = !isFinishing && !isDestroyed &&
                rebuildApiWebView(
                    reason = if (isReady == false) "bootstrap_origin_error" else "ready_await_timeout",
                    force = isReady == false,
                    expectedGeneration = preBinWaitGen
                ) &&
                apiWebViewOriginHealthy
            if (!recovered) return null
        }
    }

    val maxBridgeBytes = 15 * 1024 * 1024
    val lowerUrl = url.lowercase()
    val forceCache = "/user_avatar/" in lowerUrl ||
        "/letter_avatar_proxy/" in lowerUrl ||
        "/images/emoji/" in lowerUrl ||
        "/svg-sprite/" in lowerUrl
    val skipRetry = "/letter_avatar_proxy/" in lowerUrl ||
        "/images/emoji/" in lowerUrl ||
        "/svg-sprite/" in lowerUrl

    suspend fun invokeOnce(injectHelperFirst: Boolean): Triple<Int, String, String>? {
        val reqId = UUID.randomUUID().toString()
        val deferred = CompletableDeferred<Triple<Int, String, String>>()
        val quotedReq = JSONObject.quote(reqId)
        val quotedUrl = JSONObject.quote(url)
        val callExpr = "if (typeof window.__lindoFetchBinary === 'function') { window.__lindoFetchBinary($quotedReq, $quotedUrl, $forceCache, $skipRetry, $maxBridgeBytes); } else { window.LinDoJsBridge.onBinaryResult($quotedReq, -3, '', ''); }"
        pendingBinaryCallbacks[reqId] = deferred
        var done = false
        var dispatchedWv: WebView? = null
        return try {
            if (!apiWebViewReady.isCompleted) {
                val ready = withTimeoutOrNull(4500L) { apiWebViewReady.await() } == true
                if (!ready) return null
            }
            apiWebViewNavBarrier?.let { if (!it.await()) return null }
            val liveWv = withContext(Dispatchers.Main) {
                val wv = apiWebView ?: return@withContext null
                dispatchedWv = wv
                attachApiWebViewInTinyHost(wv)
                if (injectHelperFirst) {
                    wv.evaluateJavascript(installBinaryBridgeHelperJs, null)
                }
                wv.evaluateJavascript(callExpr, null)
                wv
            }
            if (liveWv == null) return null
            val out = withTimeoutOrNull(12_500L) {
                deferred.await()
            }
            if (out != null) done = true
            out
        } finally {
            pendingBinaryCallbacks.remove(reqId)
            val targetWv = dispatchedWv
            if (!done && targetWv != null) {
                runOnUiThread {
                    if (targetWv === apiWebView) {
                        runCatching {
                            targetWv.evaluateJavascript("if(window.__lindoCancelBinary)window.__lindoCancelBinary($quotedReq);", null)
                        }
                    }
                }
            }
        }
    }

    var fgYieldMs = 0L
    while (fgYieldMs < 560L && (LinuxDoRepository.hasInFlightForegroundApi() ||
        LinuxDoRepository.sinceLastForegroundApiFinishedMs() < 1_000L)
    ) {
        delay(80L)
        fgYieldMs += 80L
    }
    val mediaLaneSemaphore = when {
        "/images/emoji/" in lowerUrl || "/svg-sprite/" in lowerUrl || "twemoji" in lowerUrl || "noto" in lowerUrl -> webViewEmojiSemaphore
        "/user_avatar/" in lowerUrl || "/letter_avatar" in lowerUrl -> webViewAvatarSemaphore
        else -> webViewMediaSemaphore
    }
    val mediaStartMs = android.os.SystemClock.elapsedRealtime()
    mediaLaneSemaphore.acquire()
    val rawTriple = try {
        webViewTotalBinarySemaphore.acquire()
        try {
            val mediaPaceDelayMs = do_.linux.lindo.core.network.NetworkPolicyEngine.mediaTokenBucket.reserveDelayMs()
            if (mediaPaceDelayMs > 0L) delay(mediaPaceDelayMs)
            if (LinuxDoRepository.shouldPauseForSiteVerification(url) ||
                LinuxDoRepository.isRateLimitedNow() ||
                LinuxDoRepository.isBackgroundChallengeCooldownActive() ||
                do_.linux.lindo.core.network.NetworkPolicyEngine.isMediaInCooldown()
            ) {
                return null
            }
            val first = invokeOnce(injectHelperFirst = false)
            if (first != null && first.first == -3) {
                invokeOnce(injectHelperFirst = true)
            } else {
                first
            }
        } finally {
            webViewTotalBinarySemaphore.release()
        }
    } finally {
        mediaLaneSemaphore.release()
    } ?: run {
        LinDoDiagnosticLogger.recordMediaObservation(
            statusCode = 0,
            elapsedMs = android.os.SystemClock.elapsedRealtime() - mediaStartMs,
            route = "wv_bin"
        )
        return null
    }

    val (status, rawContentType, b64Body) = rawTriple
    val isBinaryChallenge = rawContentType.startsWith("__lindo_chl__|")
    val isBinary429Meta = rawContentType.startsWith("__lindo_429__|")
    val binaryRetryAfter = when {
        isBinaryChallenge -> rawContentType.removePrefix("__lindo_chl__|").takeIf { it.isNotBlank() }
        isBinary429Meta -> rawContentType.removePrefix("__lindo_429__|").takeIf { it.isNotBlank() }
        else -> null
    }
    val contentType = if (isBinaryChallenge || isBinary429Meta) "" else rawContentType
    LinDoDiagnosticLogger.recordMediaObservation(
        statusCode = status,
        elapsedMs = android.os.SystemClock.elapsedRealtime() - mediaStartMs,
        route = "wv_bin"
    )
    if (status in 200..299 && !isBinaryChallenge) {
        do_.linux.lindo.core.network.NetworkPolicyEngine.mediaTokenBucket.onSuccess2xx()
    } else if (status == 429 || isBinaryChallenge) {
        do_.linux.lindo.core.network.NetworkPolicyEngine.noteMediaRateLimit(
            isChallenge = isBinaryChallenge,
            retryAfterHeader = binaryRetryAfter
        )
        if (isBinaryChallenge) {
            LinuxDoRepository.noteBackgroundChallengeCooldown(isWrite = false)
            if (status == 429) {
                do_.linux.lindo.core.network.NetworkPolicyEngine.noteChallenge429ForLoop(background = true)
            }
        }
    }
    // A rejected payload is not a connectivity failure. Do not redownload it on restore.
    if (status == -2) return UserApiKeyAuthManager.BinaryHttpPayload(413, contentType, ByteArray(0))
    if (status <= 0) return null
    if (status !in 200..299) {
        return UserApiKeyAuthManager.BinaryHttpPayload(status, contentType, ByteArray(0))
    }
    if (b64Body.isEmpty()) return null
    return withContext(Dispatchers.Default) {
        try {
            val decoded = android.util.Base64.decode(b64Body, android.util.Base64.DEFAULT)
            if (decoded.isEmpty()) null else UserApiKeyAuthManager.BinaryHttpPayload(status, contentType, decoded)
        } catch (_: Throwable) {
            null
        }
    }
}

internal fun MainActivity.isChallengeResponse(candidate: Pair<Int, String>?): Boolean {
    if (candidate == null) return false
    return candidate.first in setOf(403, 429, 503) &&
        !LinuxDoRepository.isLocalPausedVerificationResponse(candidate.second) &&
        (candidate.second.startsWith(CF_MITIGATED_CHALLENGE_PREFIX) ||
            do_.linux.lindo.core.network.looksLikeCloudflareChallenge(candidate.second))
}

private data class PendingRustChallenge429(
    val sessionGen: Long,
    val verifyWindow: Long,
    val softTicket: String?
)

private val rustBridgePendingChallenge429 =
    java.util.concurrent.atomic.AtomicReference<PendingRustChallenge429?>(null)

internal suspend fun MainActivity.executeHttpViaRustBridgeEngine(
    url: String,
    method: String,
    formParams: Map<String, String>?,
    headers: Map<String, String>
): Pair<Int, String>? {
    val upperMethod = method.uppercase()
    val isRead = upperMethod == "GET" || upperMethod == "HEAD"
    val isBackground = headers.any { (k, v) ->
        k.equals("Discourse-Background", ignoreCase = true) && v.equals("true", ignoreCase = true)
    } || url.contains("/message-bus/")
    val isSilentTiming = url.contains("/topics/timings")
    val isApiKeyRevoke = url.contains("/user-api-key/revoke")
    // M6: Enforce foreground/background pause guard before invoking Rust BridgeEngine
    // so backgrounded app state never wakes non-timings background traffic.
    if (!UserPresenceService.isForeground && isBackground && !isSilentTiming && !isApiKeyRevoke) {
        return 0 to "[BRIDGE_DIAG:app_paused] skippedInBg=true"
    }
    val requestAccount = UserApiKeyAuthManager.sessionGeneration
    val verifyWindowAtDispatch = lastCompletedVerificationWindow
    val dispatchedCfAtDispatch = CfClearanceAuthority.incumbent
    val routeTicket = do_.linux.lindo.ech.EchGatewayManager.routeTicket()
    val callerDiagSink = kotlin.coroutines.coroutineContext[do_.linux.lindo.core.network.BridgeCallDiagSink]
    val args = kotlinx.serialization.json.buildJsonObject {
        put("url", kotlinx.serialization.json.JsonPrimitive(url))
        put("method", kotlinx.serialization.json.JsonPrimitive(upperMethod))
        if (!formParams.isNullOrEmpty()) {
            put("form", kotlinx.serialization.json.buildJsonObject {
                formParams.forEach { (k, v) -> put(k, kotlinx.serialization.json.JsonPrimitive(v)) }
            })
        }
        if (headers.isNotEmpty()) {
            put("headers", kotlinx.serialization.json.buildJsonObject {
                headers.forEach { (k, v) -> put(k, kotlinx.serialization.json.JsonPrimitive(v)) }
            })
        }
    }
    val res = do_.linux.lindo.core.NativeLindoCoreBridge.invokeAsync(
        cmd = "site_request",
        args = args,
        isBackground = isBackground,
        isRead = isRead
    )
    val obj = res.getOrNull() as? kotlinx.serialization.json.JsonObject
    if (obj == null) {
        val errMsg = res.exceptionOrNull()?.message.orEmpty()
        if (errMsg.isBlank()) return null
        // Round 14 (🔴 #1): Fail-safe default MUST be unconfirmed (`bridge_engine_err` +
        // `targetDispatched = true`) so cancelled/aborted/unknown in-flight POST /posts.json
        // calls NEVER auto-retry and duplicate posts. Only explicit structured pre-dispatch
        // markers map to `csrf_failed` (pre-send abort).
        val isExplicitPreSend = errMsg.contains("pre_send_abort") ||
            errMsg.contains("csrf_failed") ||
            errMsg.contains("内容尚未提交") ||
            errMsg.contains("发送前的连接准备中断") ||
            errMsg.contains("请先完成登录") ||
            errMsg.contains("app_paused")
        val isVerifyBlocked = errMsg.contains("请先完成已打开的站点验证") ||
            errMsg.contains("正在进行站点验证")
        val diagTag = when {
            isVerifyBlocked -> "silent_blocked_during_verify"
            isExplicitPreSend -> "csrf_failed"
            else -> "bridge_engine_err"
        }
        if (diagTag == "bridge_engine_err") {
            callerDiagSink?.targetDispatched = true
        }
        return 0 to "[BRIDGE_DIAG:$diagTag] $errMsg"
    }
    val status = obj["status"]?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toIntOrNull() } ?: 0
    val rawBody = (obj["body"] as? kotlinx.serialization.json.JsonPrimitive)?.content.orEmpty()
    val isChallenge = (obj["isChallenge"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull() == true
    val isUnauthenticated = (obj["isUnauthenticated"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull() == true
    val rateLimitedMs = (obj["rateLimitedMs"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toLongOrNull() ?: 0L
    val diagObj = obj["diag"] as? kotlinx.serialization.json.JsonObject
    val isLocalCooldown = diagObj?.get("localCooldown")?.let {
        (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull()
    } == true
    val isSharedCsrf = diagObj?.get("sharedCsrf")?.let {
        (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull()
    } == true
    val cfRay = (diagObj?.get("cfRay") as? kotlinx.serialization.json.JsonPrimitive)?.content
    val retryAfter = (diagObj?.get("retryAfter") as? kotlinx.serialization.json.JsonPrimitive)?.content
    val rateLimitReset = (diagObj?.get("rateLimitReset") as? kotlinx.serialization.json.JsonPrimitive)?.content
    val cfMitigated = (diagObj?.get("cfMitigated") as? kotlinx.serialization.json.JsonPrimitive)?.content
    val responseSource = (diagObj?.get("responseSource") as? kotlinx.serialization.json.JsonPrimitive)?.content
    val targetDispatched = diagObj?.get("targetDispatched")?.let {
        (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull()
    }
    // M6: Populate BridgeCallDiagSink so cfRay, Retry-After, RateLimit-Reset, and responseSource
    // remain intact in Android diagnostics and rate-limit handling.
    callerDiagSink?.apply {
        if (!cfRay.isNullOrBlank()) this.cfRay = cfRay
        if (!retryAfter.isNullOrBlank()) {
            this.retryAfter = retryAfter
        } else if (!isLocalCooldown && rateLimitedMs > 0L) {
            this.retryAfter = ((rateLimitedMs + 999L) / 1000L).coerceAtLeast(1L).toString()
        }
        if (!rateLimitReset.isNullOrBlank()) this.rateLimitReset = rateLimitReset
        if (!cfMitigated.isNullOrBlank() && cfMitigated.contains("challenge", ignoreCase = true)) {
            this.challengeHeader = true
        }
        if (!responseSource.isNullOrBlank()) {
            this.responseSource = responseSource
        } else if (isLocalCooldown) {
            this.responseSource = "local"
        }
        if (targetDispatched != null) {
            this.targetDispatched = targetDispatched
        } else {
            this.targetDispatched = !isLocalCooldown
        }
        if (isUnauthenticated && !isChallenge) {
            this.loggedOutHeader = true
        }
        this.isBackground = isBackground
    }
    // C2: Map Rust local synthetic pauses to Kotlin's recognized local sentinel responses so
    // LinDoNetworkStack never mistakes them for live upstream CF 403/429 challenges.
    if (isLocalCooldown || rawBody == "${CF_MITIGATED_CHALLENGE_PREFIX}verifying") {
        return if (status == 429) {
            LinuxDoRepository.localRateLimitResponse()
        } else {
            403 to "${CF_MITIGATED_CHALLENGE_PREFIX}cooldown"
        }
    }
    // C2: Exclude action-level write JSON 429s (e.g. daily like cap wait_seconds=86400) from
    // global read rate-limit freeze via canonical `shouldRecordGlobalServerRateLimit`.
    if (status == 429 && rateLimitedMs > 0L && !isSilentTiming &&
        LinuxDoRepository.shouldRecordGlobalServerRateLimit(isRead, isBackground, isChallenge, rawBody)
    ) {
        LinuxDoRepository.noteRateLimitHit(rateLimitedMs)
    }
    // M6: Report healthy foreground JSON reads to EchGatewayManager so SMART_AUTO 24h learning works.
    val trimmedRawBody = rawBody.trimStart()
    val isJsonOk = status in 200..299 && !isChallenge &&
        (trimmedRawBody.startsWith("{") || trimmedRawBody.startsWith("["))
    if (isRead && !isBackground && isJsonOk) {
        do_.linux.lindo.ech.EchGatewayManager.noteSuccessfulRead(routeTicket)
    }
    val readKey = if (isRead) "${upperMethod}:${url.substringBefore('?')}" else null
    val manualRetry = headers.any { (k, v) ->
        k.equals("X-LinDo-Force-Retry", ignoreCase = true) && v == "1"
    }
    if (isJsonOk && !isBackground && !isSilentTiming) {
        val pending = rustBridgePendingChallenge429.get()
        if (pending != null) {
            if (pending.sessionGen != requestAccount || pending.verifyWindow != verifyWindowAtDispatch) {
                rustBridgePendingChallenge429.compareAndSet(pending, null)
            } else if (!isRead || NetworkPolicyEngine.cf429Classifier.confirm(readKey, manualRetry = manualRetry)) {
                rustBridgePendingChallenge429.compareAndSet(pending, null)
                if (!isRead) {
                    NetworkPolicyEngine.cf429Classifier.reset()
                }
                CfClearanceAuthority.rehabilitateSoft429IfConfirmed(
                    pending.softTicket ?: CfClearanceAuthority.incumbent
                )
            }
        }
    }
    val body = if (isChallenge && status in setOf(403, 429, 503) && !rawBody.startsWith(CF_MITIGATED_CHALLENGE_PREFIX)) {
        CF_MITIGATED_CHALLENGE_PREFIX + rawBody
    } else {
        rawBody
    }
    // Round 15/16: Mirror foreground no-Retry-After challenge-429 soft-marking into Android's
    // `NetworkPolicyEngine` / `CfClearanceAuthority` (skipping `sharedCsrf` waiters so one
    // shared CSRF 429 exchange never double-counts across concurrent writers).
    if (!isBackground && !isSilentTiming && !isSharedCsrf &&
        status == 429 && isChallenge && rateLimitedMs <= 0L &&
        requestAccount == UserApiKeyAuthManager.sessionGeneration &&
        verifyWindowAtDispatch == lastCompletedVerificationWindow &&
        !NetworkRecoveryPolicy.androidVerifying
    ) {
        val action = NetworkPolicyEngine.handleForegroundChallenge429(
            status = 429,
            rawBody = body,
            retryAfterHeader = retryAfter,
            rateLimitResetHeader = rateLimitReset,
            operation = readKey,
            manualRetry = manualRetry
        )
        if (action is ForegroundChallenge429Action.Backoff) {
            val sessionHits = NetworkPolicyEngine.cf429Classifier.totalHitsSinceReset()
            val prevSoftTicket = rustBridgePendingChallenge429.get()
                ?.takeIf { it.sessionGen == requestAccount && it.verifyWindow == verifyWindowAtDispatch }
                ?.softTicket
            val effectiveTicket = dispatchedCfAtDispatch ?: prevSoftTicket
            rustBridgePendingChallenge429.set(
                PendingRustChallenge429(requestAccount, verifyWindowAtDispatch, effectiveTicket)
            )
            if (sessionHits >= 2 && !effectiveTicket.isNullOrBlank()) {
                CfClearanceAuthority.noteChallenged(effectiveTicket, soft429 = true)
            }
        }
    }
    return status to body
}

