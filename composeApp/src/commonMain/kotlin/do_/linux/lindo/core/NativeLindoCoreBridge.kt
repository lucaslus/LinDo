package do_.linux.lindo.core

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/** Callback interface invoked by `lindo-core` Rust Tokio tasks via Android JNI. */
interface LindoCoreHostCallback {
    fun onCoreEvent(callId: Long, eventOrError: String?, payloadJson: String)
    fun onOpenUrl(url: String): Boolean
}

/** Unified WebView host executor invoked by Rust `BridgeEngine` (`LindoHttpTransport`). */
interface LindoWebViewHostExecutor {
    fun onWebViewCommand(reqId: Long, method: String, paramsJson: String, timeoutMs: Long)
}

internal object NativeLindoCoreBridge {
    private val json = Json { ignoreUnknownKeys = true }

    val loaded: Boolean
    val loadError: String

    init {
        var ok = false
        var errMsg = ""
        try {
            runCatching { System.loadLibrary("c++_shared") }
            val loadedByName = runCatching {
                System.loadLibrary("lindo_ech")
                true
            }.recoverCatching {
                System.loadLibrary("lindo_core")
                true
            }.getOrDefault(false)

            if (!loadedByName) {
                val hostLib = findHostBuiltLibrary()
                if (hostLib != null) {
                    System.load(hostLib.canonicalPath)
                } else {
                    error("liblindo_ech / liblindo_core not found in java.library.path or workspace target")
                }
            }

            // Verify exported JNI symbols AND beta.2 Discourse Sans-IO ABI (`ug_discourse_step`) resolve on the loaded binary.
            val probe = nativeCallSync("ug_is_fake_or_tun_ipv4", """{"ip":"198.18.0.2"}""")
            val parsed = json.parseToJsonElement(probe).jsonObject
            val baseOk = parsed["ok"]?.jsonPrimitive?.booleanOrNull == true &&
                parsed["value"]?.jsonPrimitive?.booleanOrNull == true
            val stepProbe = nativeCallSync(
                "ug_discourse_step",
                """{"scope":"android","op":"normalize_short_upload_key","params":{"url":"upload://probe.png"}}"""
            )
            val stepParsed = json.parseToJsonElement(stepProbe).jsonObject
            val stepVal = stepParsed["value"] as? JsonObject
            val stepOk = stepParsed["ok"]?.jsonPrimitive?.booleanOrNull == true &&
                stepVal?.get("action")?.jsonPrimitive?.contentOrNull == "done"
            ok = baseOk && stepOk
            if (!ok) {
                errMsg = "lindo-core JNI ABI probe failed (baseOk=$baseOk, stepOk=$stepOk, stepRaw=$stepProbe)"
            }
        } catch (t: Throwable) {
            errMsg = t.message ?: t::class.java.simpleName
            ok = false
        }
        loaded = ok
        loadError = errMsg
    }

    private fun findHostBuiltLibrary(): File? {
        val osName = (System.getProperty("os.name") ?: "").lowercase()
        val libNames = when {
            osName.contains("mac") || osName.contains("darwin") -> listOf("liblindo_core.dylib")
            osName.contains("win") -> listOf("lindo_core.dll")
            else -> listOf("liblindo_core.so")
        }
        var dir: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
        repeat(5) {
            val base = dir ?: return@repeat
            for (profile in listOf("debug", "release")) {
                for (name in libNames) {
                    val candidate = File(base, "crates/lindo-core/target/$profile/$name")
                    if (candidate.isFile) {
                        return candidate
                    }
                }
            }
            dir = base.parentFile
        }
        val envTargetDir = System.getenv("CARGO_TARGET_DIR")?.trim()?.takeIf { it.isNotEmpty() }
        if (envTargetDir != null) {
            val targetBase = File(envTargetDir)
            for (profile in listOf("debug", "release")) {
                for (name in libNames) {
                    val candidate = File(targetBase, "$profile/$name")
                    if (candidate.isFile) {
                        return candidate
                    }
                }
            }
        }
        return null
    }

    private val lastCallSyncWarnMs = java.util.concurrent.atomic.AtomicLong(0L)

    private fun warnCallSyncThrottled(cmd: String, reason: String) {
        val now = System.currentTimeMillis()
        val prev = lastCallSyncWarnMs.get()
        if (now - prev >= 30_000L && lastCallSyncWarnMs.compareAndSet(prev, now)) {
            runCatching {
                do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger.warn(
                    do_.linux.lindo.core.diagnostics.DiagnosticCategory.NETWORK,
                    "LindoCoreBridge",
                    "callSync($cmd) fallback: $reason"
                )
            }
        }
    }

    fun callSync(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonElement? {
        if (!loaded) {
            warnCallSyncThrottled(cmd, "not_loaded err=${loadError ?: "none"}")
            return null
        }
        return try {
            val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
            val obj = json.parseToJsonElement(raw).jsonObject
            if (obj["ok"]?.jsonPrimitive?.booleanOrNull == true) {
                obj["value"] ?: JsonNull
            } else {
                warnCallSyncThrottled(cmd, "rust_error=${obj["error"]?.jsonPrimitive?.contentOrNull ?: "unknown"}")
                null
            }
        } catch (ce: kotlinx.coroutines.CancellationException) {
            throw ce
        } catch (t: Throwable) {
            warnCallSyncThrottled(cmd, "${t::class.simpleName}:${t.message.orEmpty().take(80)}")
            null
        }
    }

    fun requireCallSync(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonElement {
        check(loaded) { "lindo-core JNI bridge not loaded (cmd=$cmd, err=$loadError)" }
        val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
        val obj = json.parseToJsonElement(raw).jsonObject
        val ok = obj["ok"]?.jsonPrimitive?.booleanOrNull == true
        if (!ok) {
            val err = obj["error"]?.jsonPrimitive?.contentOrNull ?: "unknown error"
            error("lindo-core JNI command failed (cmd=$cmd): $err")
        }
        return obj["value"] ?: JsonNull
    }

    fun callSyncOrError(cmd: String, args: JsonObject = JsonObject(emptyMap())): Result<JsonElement> {
        if (!loaded) {
            return Result.failure(IllegalStateException("lindo-core JNI bridge not loaded (cmd=$cmd, err=$loadError)"))
        }
        return runCatching {
            val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
            val obj = json.parseToJsonElement(raw).jsonObject
            if (obj["ok"]?.jsonPrimitive?.booleanOrNull == true) {
                obj["value"] ?: JsonNull
            } else {
                throw IllegalArgumentException(obj["error"]?.jsonPrimitive?.contentOrNull ?: "unknown error")
            }
        }
    }

    fun callSyncBool(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Boolean = false): Boolean =
        (callSync(cmd, args) as? JsonPrimitive)?.booleanOrNull ?: default

    fun callSyncInt(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Int = 0): Int =
        (callSync(cmd, args) as? JsonPrimitive)?.intOrNull ?: default

    fun callSyncLong(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Long = 0L): Long =
        (callSync(cmd, args) as? JsonPrimitive)?.longOrNull ?: default

    fun callSyncDouble(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Double = 0.0): Double =
        (callSync(cmd, args) as? JsonPrimitive)?.doubleOrNull ?: default

    fun callSyncString(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: String = ""): String =
        (callSync(cmd, args) as? JsonPrimitive)?.contentOrNull ?: default

    fun callSyncNullableString(cmd: String, args: JsonObject = JsonObject(emptyMap())): String? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.contentOrNull
    }

    fun callSyncNullableInt(cmd: String, args: JsonObject = JsonObject(emptyMap())): Int? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.intOrNull
    }

    fun callSyncNullableLong(cmd: String, args: JsonObject = JsonObject(emptyMap())): Long? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.longOrNull
    }

    fun callSyncBoolOrNull(cmd: String, args: JsonObject = JsonObject(emptyMap())): Boolean? =
        (callSync(cmd, args) as? JsonPrimitive)?.booleanOrNull

    fun callSyncIntOrNull(cmd: String, args: JsonObject = JsonObject(emptyMap())): Int? =
        (callSync(cmd, args) as? JsonPrimitive)?.intOrNull

    fun callSyncStringOrNull(cmd: String, args: JsonObject = JsonObject(emptyMap())): String? =
        (callSync(cmd, args) as? JsonPrimitive)?.contentOrNull

    fun callSyncObjectOrNull(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject? =
        callSync(cmd, args) as? JsonObject

    fun callSyncObject(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject =
        (callSync(cmd, args) as? JsonObject) ?: JsonObject(emptyMap())

    fun callSyncArray(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonArray =
        (callSync(cmd, args) as? JsonArray) ?: JsonArray(emptyList())

    data class ActiveAsyncCallMeta(
        val cmd: String,
        val isBackground: Boolean,
        val isRead: Boolean,
        val createdAtWallMs: Long
    )

    private data class StampedWebViewExecutor(
        val seq: Long,
        val executor: LindoWebViewHostExecutor?
    )

    private val asyncStarted = AtomicBoolean(false)
    private val executorLock = Any()
    private val startLock = Any()
    private val webViewExecutorSeq = AtomicLong(0L)
    private val activeWebViewExecutor = java.util.concurrent.atomic.AtomicReference(
        StampedWebViewExecutor(0L, null)
    )
    private val nextAsyncCallId = AtomicLong(1L)
    private val pendingAsyncCalls = ConcurrentHashMap<Long, CompletableDeferred<Result<String>>>()
    private val activeAsyncMeta = ConcurrentHashMap<Long, ActiveAsyncCallMeta>()
    private val eventListeners = CopyOnWriteArrayList<(String, String) -> Unit>()
    @Volatile
    private var openUrlHandler: ((String) -> Boolean)? = null

    private val jniHostCallback = object : LindoCoreHostCallback {
        override fun onCoreEvent(callId: Long, eventOrError: String?, payloadJson: String) {
            if (callId > 0L) {
                activeAsyncMeta.remove(callId)
                val deferred = pendingAsyncCalls.remove(callId) ?: return
                // M2: Never parse 100KB+ JSON synchronously on Rust's Tokio worker callback thread;
                // complete with raw payload string and deserialize on `Dispatchers.Default` in caller.
                if (!eventOrError.isNullOrEmpty()) {
                    deferred.complete(Result.failure(IllegalStateException(eventOrError)))
                } else {
                    deferred.complete(Result.success(payloadJson))
                }
            } else if (!eventOrError.isNullOrEmpty()) {
                for (listener in eventListeners) {
                    runCatching { listener(eventOrError, payloadJson) }
                }
            }
        }

        override fun onOpenUrl(url: String): Boolean =
            runCatching { openUrlHandler?.invoke(url) ?: false }.getOrDefault(false)
    }

    fun startAsyncCore(
        appDataDir: String,
        appVersion: String,
        onOpenUrl: ((String) -> Boolean)? = null
    ): Boolean {
        if (!loaded) return false
        synchronized(executorLock) {
            if (onOpenUrl != null) openUrlHandler = onOpenUrl
        }
        synchronized(startLock) {
            if (asyncStarted.get()) return true
            val rc = runCatching {
                nativeStartCore(appDataDir, appVersion, jniHostCallback)
            }.getOrDefault(-1)
            if (rc >= 0) {
                asyncStarted.set(true)
                return true
            }
            return false
        }
    }

    /**
     * Clear `openUrlHandler` only if [expected] is still the currently registered handler so an
     * old Activity's `onDestroy()` never clobbers a newly recreated Activity's handler or leaks it.
     */
    fun clearOpenUrlHandler(expected: (String) -> Boolean) {
        synchronized(executorLock) {
            if (openUrlHandler === expected) {
                openUrlHandler = null
            }
        }
    }

    fun setForeground(active: Boolean) {
        if (!loaded || !asyncStarted.get()) return
        runCatching { nativeSetForeground(active) }
    }

    fun notifyNetworkChanged(networkSnapshotJson: String = "{}") {
        if (!loaded || !asyncStarted.get()) return
        runCatching { nativeNotifyNetworkChanged(networkSnapshotJson) }
    }

    fun notifyUiActivity(activityJson: String) {
        if (!loaded || !asyncStarted.get()) return
        runCatching { nativeNotifyUiActivity(activityJson) }
    }

    fun isAsyncCoreStarted(): Boolean = loaded && asyncStarted.get()

    fun isWebViewHostRegistered(): Boolean = loaded && activeWebViewExecutor.get().executor != null

    fun addCoreEventListener(listener: (event: String, payloadJson: String) -> Unit): () -> Unit {
        eventListeners.add(listener)
        return { eventListeners.remove(listener) }
    }

    /**
     * Lock-free sequence-stamped registration (never holds any JVM monitor across native quiesce).
     * Intended to be driven from the Activity lifecycle thread; concurrent callers reconcile
     * native registration to the latest sequence winner if superseded in flight.
     */
    fun registerWebViewHost(executor: LindoWebViewHostExecutor?): Boolean {
        if (!loaded) return false
        val next = StampedWebViewExecutor(webViewExecutorSeq.incrementAndGet(), executor)
        val prev = activeWebViewExecutor.getAndSet(next)
        val ok = runCatching { nativeRegisterWebViewExecutor(executor) >= 0 }.getOrDefault(false)
        if (!ok) {
            activeWebViewExecutor.compareAndSet(next, prev)
            return false
        }
        val latest = activeWebViewExecutor.get()
        if (latest.seq != next.seq && latest.executor !== executor) {
            runCatching { nativeRegisterWebViewExecutor(latest.executor) }
        }
        return true
    }

    /**
     * Unregister only if [expected] is still the currently active host executor.
     * Prevents an old destroyed `MainActivity.onDestroy()` from clearing a newly recreated
     * `MainActivity.onCreate()`'s active executor, without holding any lock across native quiesce.
     */
    fun unregisterWebViewHost(expected: LindoWebViewHostExecutor): Boolean {
        if (!loaded) return false
        var stamped: StampedWebViewExecutor
        while (true) {
            val cur = activeWebViewExecutor.get()
            if (cur.executor !== expected) return false
            val next = StampedWebViewExecutor(webViewExecutorSeq.incrementAndGet(), null)
            if (activeWebViewExecutor.compareAndSet(cur, next)) {
                stamped = next
                break
            }
        }
        val ok = runCatching { nativeRegisterWebViewExecutor(null) >= 0 }.getOrDefault(false)
        if (!ok) {
            activeWebViewExecutor.compareAndSet(stamped, StampedWebViewExecutor(stamped.seq, expected))
            return false
        }
        val latest = activeWebViewExecutor.get()
        if (latest.seq != stamped.seq && latest.executor != null) {
            runCatching { nativeRegisterWebViewExecutor(latest.executor) }
        }
        return true
    }

    fun completeWebViewCommand(reqId: Long, ok: Boolean, resultOrErrJson: String) {
        if (!loaded || reqId <= 0L) return
        runCatching { nativeCompleteWebViewCommand(reqId, ok, resultOrErrJson) }
    }

    fun cancelCore(callId: Long): Int {
        if (!loaded || callId <= 0L) return 0
        return runCatching { nativeCancelCore(callId) }.getOrDefault(0)
    }

    /**
     * C6/D4: Abort matching in-flight Rust `lindo_core_invoke` calls (used by `MainActivity.abortPendingHttpRequests`
     * on `app_paused`, `ech_route_changed`, and stale request reaping) so PriorityGate(3, 1) slots
     * and PENDING_WEBVIEW_CALLS release immediately and JS fetch/upload requests receive best-effort
     * `AbortController` cancellation (matching `lindo_core.h`; async media/host IPC drain independently).
     */
    fun cancelMatchingAsyncCalls(
        tag: String,
        predicate: (ActiveAsyncCallMeta) -> Boolean
    ): Int {
        if (!loaded) return 0
        val matched = activeAsyncMeta.entries.filter { (_, meta) -> predicate(meta) }
            .map { it.key to it.value.isRead }
        var aborted = 0
        for ((callId, isRead) in matched) {
            activeAsyncMeta.remove(callId)
            val deferred = pendingAsyncCalls.remove(callId)
            if (deferred != null && !deferred.isCompleted) {
                val safeTag = tag.replace("\"", "").replace("\\", "")
                val errJson = if (isRead) {
                    """{"code":"aborted","messageZh":"请求已取消","status":0,"retryable":false,"isChallenge":false,"isUnauthenticated":false,"rawError":"[$safeTag] request_cancelled"}"""
                } else {
                    """{"code":"unconfirmed","messageZh":"网络切换或页面回收中断了请求，提交结果暂未确认，请先刷新核对后再操作","status":0,"retryable":false,"isChallenge":false,"isUnauthenticated":false,"rawError":"[$safeTag] request_cancelled"}"""
                }
                if (deferred.complete(Result.failure(IllegalStateException(errJson)))) {
                    aborted++
                }
            }
            cancelCore(callId)
        }
        return aborted
    }

    suspend fun invokeAsync(
        cmd: String,
        args: JsonObject = JsonObject(emptyMap()),
        isBackground: Boolean = false,
        isRead: Boolean = true
    ): Result<JsonElement> {
        if (!loaded || !asyncStarted.get()) {
            return Result.failure(IllegalStateException("lindo-core async engine not started (cmd=$cmd)"))
        }
        val callId = nextAsyncCallId.getAndIncrement()
        val deferred = CompletableDeferred<Result<String>>()
        pendingAsyncCalls[callId] = deferred
        activeAsyncMeta[callId] = ActiveAsyncCallMeta(
            cmd = cmd,
            isBackground = isBackground,
            isRead = isRead,
            createdAtWallMs = System.currentTimeMillis()
        )
        val rc = runCatching {
            nativeInvokeCore(callId, cmd, json.encodeToString(JsonObject.serializer(), args))
        }.getOrDefault(-1)
        if (rc < 0) {
            pendingAsyncCalls.remove(callId)
            activeAsyncMeta.remove(callId)
            return Result.failure(IllegalStateException("lindo-core nativeInvokeCore failed (cmd=$cmd, rc=$rc)"))
        }
        // M2: If `cancelMatchingAsyncCalls` raced in between map insertion and `nativeInvokeCore` returning,
        // `deferred` is already completed while Rust just registered `callId` — cancel it now.
        if (deferred.isCompleted) {
            cancelCore(callId)
        }
        val rawResult = try {
            deferred.await()
        } catch (cancelled: Throwable) {
            pendingAsyncCalls.remove(callId)
            activeAsyncMeta.remove(callId)
            // C6/D4: Propagate coroutine cancellation directly to Rust so Tokio aborts the future,
            // releases PriorityGate(3, 1) / PENDING_WEBVIEW_CALLS, and triggers best-effort JS
            // fetch/upload `AbortController` cancellation (matching `lindo_core.h`).
            cancelCore(callId)
            throw cancelled
        } finally {
            activeAsyncMeta.remove(callId)
        }
        return rawResult.fold(
            onSuccess = { payloadJson ->
                withContext(Dispatchers.Default) {
                    runCatching {
                        val trimmed = payloadJson.trim()
                        if (trimmed.isEmpty()) JsonNull else json.parseToJsonElement(trimmed)
                    }
                }
            },
            onFailure = { Result.failure(it) }
        )
    }

    external fun nativeCallSync(cmd: String, argsJson: String): String
    external fun nativeStartCore(appDataDir: String, appVersion: String, callback: LindoCoreHostCallback): Int
    external fun nativeInvokeCore(callId: Long, cmd: String, argsJson: String): Int
    external fun nativeCancelCore(callId: Long): Int
    external fun nativeRegisterWebViewExecutor(executor: LindoWebViewHostExecutor?): Int
    external fun nativeSetForeground(active: Boolean)
    external fun nativeNotifyUiActivity(activityJson: String)
    external fun nativeNotifyNetworkChanged(networkSnapshotJson: String)
    external fun nativeCompleteWebViewCommand(reqId: Long, ok: Boolean, resultOrErrJson: String)
}
