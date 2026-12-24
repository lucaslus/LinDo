// @contract
// Owned state:    none (MainActivity extension functions / modal composable; state remains on MainActivity)
// Inputs/Events:  executeUploadViaRustBridgeEngine, executeUploadBase64ViaRustBridgeEngine, executeMultipartUploadViaWebViewBridge, uploadOnce
// Forbidden:      changing lock/mutex acquisition order or lifecycle callback sequence
// Log tag:        [webview.upload]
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


internal suspend fun MainActivity.executeUploadViaRustBridgeEngine(
    fileName: String,
    mimeType: String,
    rawBytes: ByteArray
): Pair<Int, String>? {
    val base64Bytes = withContext(Dispatchers.Default) {
        android.util.Base64.encodeToString(rawBytes, android.util.Base64.NO_WRAP)
    }
    return executeUploadBase64ViaRustBridgeEngine(fileName, mimeType, base64Bytes)
}

internal suspend fun MainActivity.executeUploadBase64ViaRustBridgeEngine(
    fileName: String,
    mimeType: String,
    base64Bytes: String
): Pair<Int, String>? {
    val uploadType = kotlin.coroutines.coroutineContext[do_.linux.lindo.core.network.ActiveUploadTypeContext]
        ?.uploadType?.takeIf { it.isNotBlank() } ?: "composer"
    val args = kotlinx.serialization.json.buildJsonObject {
        put("filename", kotlinx.serialization.json.JsonPrimitive(fileName))
        put("mime", kotlinx.serialization.json.JsonPrimitive(mimeType))
        put("dataBase64", kotlinx.serialization.json.JsonPrimitive(base64Bytes))
        put("uploadType", kotlinx.serialization.json.JsonPrimitive(uploadType))
    }
    val res = do_.linux.lindo.core.NativeLindoCoreBridge.invokeAsync(
        cmd = "site_upload",
        args = args,
        isBackground = false,
        isRead = false
    )
    val obj = res.getOrNull() as? kotlinx.serialization.json.JsonObject
    if (obj == null) {
        val errMsg = res.exceptionOrNull()?.message.orEmpty()
        return if (errMsg.isNotBlank()) 0 to "[BRIDGE_DIAG:bridge_upload_err] $errMsg" else null
    }
    val status = obj["status"]?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toIntOrNull() } ?: 0
    val rawBody = (obj["body"] as? kotlinx.serialization.json.JsonPrimitive)?.content.orEmpty()
    val isChallenge = (obj["isChallenge"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull() == true
    val diagObj = obj["diag"] as? kotlinx.serialization.json.JsonObject
    val isLocalCooldown = diagObj?.get("localCooldown")?.let {
        (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull()
    } == true
    if (isLocalCooldown || rawBody == "${CF_MITIGATED_CHALLENGE_PREFIX}verifying") {
        return if (status == 429) {
            LinuxDoRepository.localRateLimitResponse()
        } else {
            403 to "${CF_MITIGATED_CHALLENGE_PREFIX}cooldown"
        }
    }
    val body = if (isChallenge && status in setOf(403, 429, 503) && !rawBody.startsWith(CF_MITIGATED_CHALLENGE_PREFIX)) {
        CF_MITIGATED_CHALLENGE_PREFIX + rawBody
    } else {
        rawBody
    }
    return status to body
}

internal suspend fun MainActivity.executeMultipartUploadViaWebViewBridge(
    fileName: String,
    mimeType: String,
    base64Bytes: String
): Pair<Int, String>? {
    val rawBytes = withContext(Dispatchers.Default) {
        runCatching { android.util.Base64.decode(base64Bytes, android.util.Base64.DEFAULT) }.getOrNull()
    } ?: return null
    return executeMultipartUploadViaWebViewBridge(fileName, mimeType, rawBytes)
}

internal suspend fun MainActivity.executeMultipartUploadViaWebViewBridge(
    fileName: String,
    mimeType: String,
    rawBytes: ByteArray
): Pair<Int, String>? {
    val coordinator = do_.linux.lindo.core.network.NetworkPolicyEngine.verifyCoordinator
    val callerDeadline = kotlin.coroutines.coroutineContext[do_.linux.lindo.core.network.ActiveCallDeadlineContext]?.deadline
    if (coordinator.isActive()) {
        callerDeadline?.pause()
        try {
            coordinator.awaitActiveFlightIfAny(upgradeTo = do_.linux.lindo.core.network.VerifyPresentation.BLOCKING)
        } finally {
            callerDeadline?.resume()
        }
    }
    return uploadOnce(fileName, mimeType, rawBytes)
}

internal suspend fun MainActivity.uploadOnce(fileName: String, mimeType: String, rawBytes: ByteArray): Pair<Int, String>? {
    if (androidLindoWebViewHost.isRegistered() &&
        (androidLindoWebViewHost.bridgeModalVisible || androidLindoWebViewHost.modalVisible)
    ) {
        return 403 to "${CF_MITIGATED_CHALLENGE_PREFIX}cooldown"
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
    val preWaitGen = apiWebViewGeneration
    val isReady = withTimeoutOrNull(8_000L) { apiWebViewReady.await() }
    if (isReady != true || !apiWebViewOriginHealthy) {
        val recovered = if (androidLindoWebViewHost.isRegistered()) {
            ensureBridgeOriginDocumentInPlace()
        } else {
            UserPresenceService.isForeground &&
                !isFinishing &&
                !isDestroyed &&
                rebuildApiWebView(
                    reason = if (isReady == false) "bootstrap_origin_error" else "ready_await_timeout",
                    force = isReady == false,
                    expectedGeneration = preWaitGen
                ) &&
                apiWebViewOriginHealthy
        }
        if (!recovered) {
            return null
        }
    }

    val uploadType = kotlin.coroutines.coroutineContext[do_.linux.lindo.core.network.ActiveUploadTypeContext]
        ?.uploadType?.takeIf { it.isNotBlank() } ?: "composer"
    val uploadTypeQuoted = JSONObject.quote(uploadType)
    val reqId = UUID.randomUUID().toString()
    val reqIdQuoted = JSONObject.quote(reqId)
    val deferred = CompletableDeferred<Pair<Int, String>>()
    val requestAccount = UserApiKeyAuthManager.sessionGeneration
    val createdWallMs = System.currentTimeMillis()

    webViewForegroundHttpSemaphore.acquire()
    var completedFromJs = false
    var dispatchedWv: WebView? = null
    var verificationWindowAtDispatch = 0L
    var dispatchedClearances: List<String> = emptyList()
    var rawRetryAfter: String? = null
    var uploadResult: Pair<Int, String>? = null
    val uploadRoute = do_.linux.lindo.core.network.EchRoutingPolicy.snapshot
    var uploadMeta: MainActivity.PendingHttpEdgeMeta? = null
    try {
        if (LinuxDoRepository.isRateLimitedNow()) {
            return LinuxDoRepository.localRateLimitResponse()
        }
        LinuxDoRepository.requireConfirmedWriteSession()
        pendingUploadPayloads[reqId] = rawBytes
        pendingHttpCallbacks[reqId] = deferred
        pendingHttpMeta[reqId] = MainActivity.PendingHttpMeta(
            isBackground = false,
            isRead = false,
            createdAtWallMs = createdWallMs,
            docEpoch = apiWebViewDocEpoch.get()
        )
        if (apiWebView == null && !isFinishing && !isDestroyed) {
            withContext(Dispatchers.Main) {
                if (apiWebView == null && !isFinishing && !isDestroyed) {
                    initPersistentApiWebView()
                }
            }
        }
        if (!apiWebViewReady.isCompleted || !apiWebViewOriginHealthy) {
            val postAcquireGen = apiWebViewGeneration
            val readyAfterAcquire = withTimeoutOrNull(8_000L) { apiWebViewReady.await() }
            if (readyAfterAcquire != true || !apiWebViewOriginHealthy) {
                val recovered = if (androidLindoWebViewHost.isRegistered()) {
                    ensureBridgeOriginDocumentInPlace()
                } else {
                    UserPresenceService.isForeground &&
                        !isFinishing &&
                        !isDestroyed &&
                        rebuildApiWebView(
                            reason = if (readyAfterAcquire == false) "bootstrap_origin_error" else "ready_await_timeout",
                            force = readyAfterAcquire == false,
                            expectedGeneration = postAcquireGen
                        ) &&
                        apiWebViewOriginHealthy
                }
                if (!recovered) {
                    return null
                }
            }
        }

        apiWebViewNavBarrier?.let { if (!it.await()) return null }
        if (NetworkRecoveryPolicy.androidVerifying) return null
        val preCookieStr = MainActivity.runOnCookieIo {
            val cm = MainActivity.currentWebViewCookieManager()
            val cookieStr = ensureAuthCookiesInWebKit(cm, "before POST /uploads.json #${reqId.take(8)}")
            dispatchedClearances = getAllCookieValues(cookieStr, "cf_clearance")
            if (cookieStr.isNotBlank() && requestAccount == UserApiKeyAuthManager.sessionGeneration && !SavedAccounts.busy) {
                CookieSentinel.syncFromAuthoritativeBrowserCookieString(
                    cookieStr,
                    allowAuthCookies = UserApiKeyAuthManager.isAuthorized()
                )
            }
            cookieStr
        }
        val hasBrowserSessionAtUpload = hasCookieNamed(preCookieStr, "_t")
        val fallbackUserApiKey = if (!hasBrowserSessionAtUpload) {
            UserApiKeyAuthManager.getApiKey()?.takeIf { it.isNotBlank() }
        } else {
            null
        }
        val fallbackUserApiClientId = if (!fallbackUserApiKey.isNullOrBlank()) {
            UserApiKeyAuthManager.getClientId().takeIf { it.isNotBlank() }
        } else {
            null
        }
        LinuxDoRepository.requireBrowserWriteCredential(
            hasBrowserSessionAtUpload,
            !fallbackUserApiKey.isNullOrBlank()
        )
        val launched = withContext(Dispatchers.Main) {
            if (NetworkRecoveryPolicy.androidVerifying || NetworkRecoveryPolicy.androidSigningIn ||
                requestAccount != UserApiKeyAuthManager.sessionGeneration) return@withContext false
            val liveWv = apiWebView ?: return@withContext false
            verificationWindowAtDispatch = lastCompletedVerificationWindow
            dispatchedWv = liveWv
            pendingHttpMeta[reqId] = MainActivity.PendingHttpMeta(
                isBackground = false,
                isRead = false,
                createdAtWallMs = createdWallMs,
                docEpoch = apiWebViewDocEpoch.get()
            )
            attachApiWebViewInTinyHost(liveWv)
            if (UserPresenceService.isForeground) {
                liveWv.onResume()
                liveWv.resumeTimers()
            }
            val initialCachedCsrf = LinuxDoRepository.getCachedCsrfToken().orEmpty()
            val currentCsrfOwner = csrfOwnerTag(preCookieStr)
            val hasBrowserSessionCookie = hasBrowserSessionAtUpload
            val apiKeyQuoted = JSONObject.quote(fallbackUserApiKey.orEmpty())
            val clientIdQuoted = JSONObject.quote(fallbackUserApiClientId.orEmpty())

            val jsCode = """
                (async function() {
                    window.__lindoActiveHttp = window.__lindoActiveHttp || {};
                    window.__lindoCancelHttp = window.__lindoCancelHttp || function(id) {
                        const cancelFn = window.__lindoActiveHttp && window.__lindoActiveHttp[id];
                        if (cancelFn) {
                            delete window.__lindoActiveHttp[id];
                            try { cancelFn(); } catch (_) {}
                        }
                    };
                    const reqKey = $reqIdQuoted;
                    let cancelledByKotlin = false;
                    const controller = new AbortController();
                    window.__lindoActiveHttp[reqKey] = function() {
                        cancelledByKotlin = true;
                        try { controller.abort(); } catch (_) {}
                    };
                    const timer = setTimeout(() => {
                        try { controller.abort(); } catch (_) {}
                    }, 90000);
                    let csrfLastStatus = 0;
                    let csrfLastBody = '';
                    let csrfLastMitigated = '';
                    let csrfLastRetryAfter = '';
                    let targetDispatched = false;
                    let csrfHeaders;
                    function reportUpload(status, body, cfMitigated, retryAfter, source = 'local', headers) {
                        if (cancelledByKotlin) return;
                        if (window.LinDoJsBridge && window.LinDoJsBridge.onHttpResultDiag) {
                            const reset = headers && (headers.get('x-ratelimit-reset') || headers.get('ratelimit-reset') || headers.get('x-rate-limit-reset'));
                            window.LinDoJsBridge.onHttpResultDiag(reqKey, status, body || '', cfMitigated || '',
                                retryAfter || '', '', (headers && headers.get('cf-ray')) || '',
                                (headers && headers.get('server')) || '', '', source, targetDispatched, reset || '');
                        } else if (window.LinDoJsBridge && window.LinDoJsBridge.onHttpResultWithRetryAfter) {
                            window.LinDoJsBridge.onHttpResultWithRetryAfter(reqKey, status, body || '', cfMitigated || '', retryAfter || '');
                        } else if (window.LinDoJsBridge && window.LinDoJsBridge.onHttpResultWithMeta) {
                            window.LinDoJsBridge.onHttpResultWithMeta(reqKey, status, body || '', cfMitigated || '');
                        } else if (window.LinDoJsBridge) {
                            window.LinDoJsBridge.onHttpResult(reqKey, status, body || '');
                        }
                    }
                    async function refreshCsrfToken(forceFresh) {
                        if (!forceFresh) {
                            const metaCsrf = document.querySelector('meta[name="csrf-token"]');
                            const cached = window.__lindoCsrf || (metaCsrf && metaCsrf.content);
                            if (cached) return cached;
                        }
                        try {
                            const csrfOpts = {
                                headers: { 'Accept': 'application/json, text/javascript, */*; q=0.01', 'X-Requested-With': 'XMLHttpRequest' },
                                credentials: 'include',
                                cache: 'no-cache',
                                referrerPolicy: 'strict-origin-when-cross-origin',
                                signal: controller.signal
                            };
                            if (window.location.origin === 'https://linux.do') {
                                csrfOpts.referrer = 'https://linux.do/';
                            }
                            const csrfResp = await fetch('https://linux.do/session/csrf.json', csrfOpts);
                            csrfHeaders = csrfResp.headers;
                            csrfLastStatus = csrfResp.status || 0;
                            csrfLastMitigated = csrfResp.headers.get('cf-mitigated') || '';
                            csrfLastRetryAfter = csrfResp.headers.get('Retry-After') || '';
                            if (csrfResp.ok && !csrfLastMitigated) {
                                const csrfData = await csrfResp.json();
                                if (csrfData && csrfData.csrf) {
                                    window.__lindoCsrf = csrfData.csrf;
                                    if (window.LinDoJsBridge && window.LinDoJsBridge.onCsrfTokenUpdated) {
                                        window.LinDoJsBridge.onCsrfTokenUpdated(csrfData.csrf);
                                    }
                                    return csrfData.csrf;
                                }
                            } else {
                                csrfLastBody = await csrfResp.text();
                            }
                        } catch (_) {}
                        return '';
                    }
                    try {
                        const hdrs = {
                            'Accept': 'application/json, text/javascript, */*; q=0.01',
                            'X-Requested-With': 'XMLHttpRequest',
                            'Discourse-Present': 'true'
                        };
                        const userApiKey = $apiKeyQuoted;
                        const userApiClientId = $clientIdQuoted;
                        if ($hasBrowserSessionCookie) {
                            hdrs['Discourse-Logged-In'] = 'true';
                        } else if (userApiKey) {
                            hdrs['User-Api-Key'] = userApiKey;
                            if (userApiClientId) hdrs['User-Api-Client-Id'] = userApiClientId;
                        }
                        if ($hasBrowserSessionCookie || !userApiKey) {
                            const currentOwner = ${JSONObject.quote(currentCsrfOwner)};
                            let ownerChanged = false;
                            if (window.__lindoCsrfCookieOwner !== currentOwner) {
                                ownerChanged = true;
                                window.__lindoCsrf = null;
                                window.__lindoCsrfPromise = null;
                                window.__lindoCsrfCookieOwner = currentOwner;
                            }
                            const kotlinCsrf = ${JSONObject.quote(initialCachedCsrf)};
                            if (!kotlinCsrf) {
                                window.__lindoCsrf = null;
                            } else if (!ownerChanged) {
                                window.__lindoCsrf = kotlinCsrf;
                            }
                            const csrf = await refreshCsrfToken(false);
                            if (!csrf) {
                                reportUpload(csrfLastStatus || 0, csrfLastBody, csrfLastMitigated, csrfLastRetryAfter, 'csrf', csrfHeaders);
                                return;
                            }
                            hdrs['X-CSRF-Token'] = csrf;
                        }
                        const totalLen = (window.LinDoJsBridge && window.LinDoJsBridge.getUploadByteLength)
                            ? window.LinDoJsBridge.getUploadByteLength(reqKey)
                            : -1;
                        if (totalLen < 0) {
                            reportUpload(0, '', '');
                            return;
                        }
                        const chunkBytes = 196608;
                        const chunks = [];
                        for (let offset = 0; offset < totalLen; offset += chunkBytes) {
                            if (cancelledByKotlin) return;
                            const chunkB64 = window.LinDoJsBridge.readUploadChunkBase64(reqKey, offset, chunkBytes);
                            if (!chunkB64) {
                                reportUpload(0, '', '');
                                return;
                            }
                            const binStr = atob(chunkB64);
                            const len = binStr.length;
                            const part = new Uint8Array(len);
                            for (let i = 0; i < len; i++) {
                                part[i] = binStr.charCodeAt(i);
                            }
                            chunks.push(part);
                        }
                        const blob = new Blob(chunks, { type: ${JSONObject.quote(mimeType)} });
                        function buildFormData() {
                            const fd = new FormData();
                            fd.append('upload_type', $uploadTypeQuoted);
                            fd.append('type', $uploadTypeQuoted);
                            fd.append('synchronous', 'true');
                            fd.append('files[]', blob, ${JSONObject.quote(fileName)});
                            return fd;
                        }
                        function buildUploadOpts() {
                            const uo = {
                                method: 'POST',
                                headers: hdrs,
                                body: buildFormData(),
                                credentials: 'include',
                                referrerPolicy: 'strict-origin-when-cross-origin',
                                signal: controller.signal
                            };
                            if (window.location.origin === 'https://linux.do') {
                                uo.referrer = 'https://linux.do/';
                            }
                            return uo;
                        }
                        const uploadOptions = buildUploadOpts();
                        targetDispatched = true;
                        let resp = await fetch('https://linux.do/uploads.json', uploadOptions);
                        let text = await resp.text();
                        let cfMitigated = (resp && resp.headers && resp.headers.get('cf-mitigated')) || '';
                        if (!cfMitigated && (resp.status === 403 || resp.status === 422) && /csrf|invalid authenticity token|bad csrf/i.test(text)) {
                            window.__lindoCsrf = null;
                            if (window.LinDoJsBridge && window.LinDoJsBridge.onCsrfTokenUpdated) {
                                window.LinDoJsBridge.onCsrfTokenUpdated('');
                            }
                        }
                        reportUpload(resp.status, text, cfMitigated, resp.headers.get('Retry-After'), 'target', resp.headers);
                    } catch (err) {
                        reportUpload(0, '', '');
                    } finally {
                        clearTimeout(timer);
                        if (window.__lindoActiveHttp) {
                            delete window.__lindoActiveHttp[reqKey];
                        }
                    }
                })();
            """.trimIndent()

            liveWv.evaluateJavascript(jsCode, null)
            true
        }
        if (!launched) return null

        val response = withTimeoutOrNull(92_000L) {
            deferred.await()
        }
        uploadResult = response
        if (response != null) {
            completedFromJs = true
        }
        MainActivity.runOnCookieIo {
            val cm = runCatching { MainActivity.currentWebViewCookieManager() }.getOrNull()
            val latestCookies = runCatching { cm?.getCookie("https://linux.do") }.getOrNull().orEmpty()
            if (requestAccount == UserApiKeyAuthManager.sessionGeneration && !SavedAccounts.busy) {
                if (latestCookies.isNotBlank()) {
                    CookieSentinel.syncFromAuthoritativeBrowserCookieString(
                        latestCookies,
                        allowAuthCookies = UserApiKeyAuthManager.isAuthorized()
                    )
                    lastObservedCookieSnapshot = latestCookies
                    lastCookieFlushEpochMs = System.currentTimeMillis()
                }
                runCatching { cm?.flush() }
            }
        }
    } finally {
        pendingUploadPayloads.remove(reqId)
        pendingHttpCallbacks.remove(reqId)
        pendingHttpMeta.remove(reqId)
        rawRetryAfter = pendingHttpRetryAfter.remove(reqId)
        uploadMeta = pendingHttpEdgeMeta.remove(reqId)
        val targetWv = dispatchedWv
        if (!completedFromJs && targetWv != null) {
            runOnUiThread {
                if (targetWv === apiWebView) {
                    runCatching {
                        targetWv.evaluateJavascript(
                            "if(window.__lindoCancelHttp)window.__lindoCancelHttp($reqIdQuoted);",
                            null
                        )
                    }
                }
            }
        }
        webViewForegroundHttpSemaphore.release()
    }

    if (uploadResult?.first == MainActivity.REBUILD_ABORTED_STATUS) return null

    // Report the actual failing step, never a file name, upload body or CSRF token.
    val meta = uploadMeta
    val status = uploadResult?.first ?: 0
    if (meta != null && status >= 400 && meta.responseSource in setOf("csrf", "target")) {
        val preflight = meta.responseSource == "csrf"
        LinDoDiagnosticLogger.recordHttpFailure(
            method = if (preflight) "GET" else "POST",
            url = if (preflight) "https://linux.do/session/csrf.json" else "https://linux.do/uploads.json",
            statusCode = status, transport = "WebViewUpload",
            elapsedMs = (System.currentTimeMillis() - createdWallMs).coerceAtLeast(0L),
            cfMitigated = if (meta.challengeHeader) "challenge" else null,
            cfRay = meta.cfRay, retryAfter = meta.retryAfterHeader, server = meta.server,
            rateLimitReset = meta.rateLimitReset, routeAtStart = uploadRoute,
            inferredChallenge = isChallengeResponse(uploadResult),
            responseSnippet = uploadResult?.second?.takeIf { status == 429 },
            diagnosticMeta = "bg=false request=${reqId.take(8)} source=${meta.responseSource} " +
                "operation=upload targetDispatched=${meta.targetDispatched}"
        )
    }

    if (isChallengeResponse(uploadResult)) {
        if (uploadResult?.first == 429) {
            withContext(Dispatchers.Main.immediate) {
                if (requestAccount != UserApiKeyAuthManager.sessionGeneration || NetworkRecoveryPolicy.androidVerifying) return@withContext
                if (verificationWindowAtDispatch != lastCompletedVerificationWindow) return@withContext
                when (
                    val action = NetworkPolicyEngine.handleForegroundChallenge429(
                        status = 429,
                        rawBody = uploadResult.second,
                        retryAfterHeader = rawRetryAfter
                    )
                ) {
                    ForegroundChallenge429Action.Ignore -> Unit
                    is ForegroundChallenge429Action.Backoff -> {
                        val sessionHits = NetworkPolicyEngine.cf429Classifier.totalHitsSinceReset()
                        if (sessionHits >= 2) {
                            dispatchedClearances.forEach { CfClearanceAuthority.noteChallenged(it, soft429 = true) }
                        }
                        val missingClearanceColdChallenge =
                            dispatchedClearances.isEmpty() &&
                                !CfClearanceAuthority.hasHealthyIncumbent() &&
                                rawRetryAfter.isNullOrBlank()
                        val globalCooldownMs = NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(
                            classifierRemainingMs = action.remainingMs,
                            sessionHits = sessionHits,
                            missingClearanceColdChallenge = missingClearanceColdChallenge
                        )
                        LinuxDoRepository.noteForegroundChallenge429Cooldown(globalCooldownMs)
                        val echSnap = do_.linux.lindo.core.network.EchRoutingPolicy.snapshot
                        if (do_.linux.lindo.core.network.NetworkPolicyEngine.challengeLoopDetector
                                .shouldRotateEchStickyIpOnChallenge429(
                                    echActive = echSnap.active,
                                    verifying = NetworkRecoveryPolicy.androidVerifying
                                )
                        ) {
                            do_.linux.lindo.ech.EchGatewayManager.rotateStickyIpForChallengeAsync()
                        }
                        LinDoDiagnosticLogger.info(DiagnosticCategory.NETWORK, "SiteVerify",
                            "Foreground upload challenge-429 (request=${reqId.take(8)}, backoffMs=${action.remainingMs}, globalCoolMs=$globalCooldownMs, hits=${NetworkPolicyEngine.cf429Classifier.currentConsecutiveHits()}/$sessionHits, markedChallenged=${sessionHits >= 2})")
                    }
                }
            }
        } else {
            withContext(Dispatchers.Main.immediate) {
                if (requestAccount != UserApiKeyAuthManager.sessionGeneration || NetworkRecoveryPolicy.androidVerifying) return@withContext
                if (verificationWindowAtDispatch != lastCompletedVerificationWindow) return@withContext
                dispatchedClearances.forEach { CfClearanceAuthority.noteChallenged(it) }
                NetworkPolicyEngine.noteForegroundWriteChallenge()
                ScreenTrackEngine.pauseAndDropForSiteVerification()
                NetworkPolicyEngine.updateVerifyAttentionNeeded(true)
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.NETWORK,
                    "SiteVerify",
                    "Site requested verification during media upload (request=${reqId.take(8)}, status=${uploadResult?.first})"
                )

            }
        }
    }
    return uploadResult
}

