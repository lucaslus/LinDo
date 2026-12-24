// DO NOT ADD LOGIC: thin policy forwarding facade; adapters live in core/policy/*.kt.
package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.math.max


object NetworkPolicyEngine {
    const val CF_NEAR_EXPIRY_SILENT_REFRESH_SECS: Long = 10L * 3600L + 1800L
    const val FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS: Long = 6_000L

    val verifyCoordinator = VerifyCoordinator.sharedSingleton()
    val cf429Classifier = Cf429AdaptiveClassifier.sharedSingleton()
    val slidingWindowPacer = SlidingWindowPacer.sharedSingleton()
    val echDirectMicroPacer = EchDirectMicroPacer.sharedSingleton()
    val backgroundPacer = BackgroundRequestPacer.sharedSingleton()
    val apiTokenBucket = AdaptiveTokenBucket.sharedSingleton("api")
    val mediaTokenBucket = AdaptiveTokenBucket.sharedSingleton("media")
    val priorityGate = PriorityGate(maxInflight = 3, maxLowInflight = 1)
    val timeoutBlackholeDetector = TimeoutBlackholeDetector.sharedSingleton()
    val backgroundChallengeTracker = BackgroundChallengeTracker.sharedSingleton()
    val challengeLoopDetector = ChallengeLoopDetector.sharedSingleton()

    private fun status(nowMs: Long = System.currentTimeMillis()): JsonObject =
        safeJniObject(
            "ug_net_query_status",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
            }
        )

    fun isMediaInCooldown(nowMs: Long = System.currentTimeMillis()): Boolean =
        status(nowMs)["mediaInCooldown"]?.jsonPrimitive?.booleanOrNull ?: false

    fun noteMediaRateLimit(
        isChallenge: Boolean,
        retryAfterHeader: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long = safeJniLong(
        "ug_net_note_media_rate_limit",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("isChallenge", isChallenge)
            put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", nowMs)
        },
        default = if (isChallenge) 8_000L else 4_000L
    )

    fun clearMediaCooldown() {
        safeJniVoid(
            "ug_net_clear_media_cooldown",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    var challengeLoopHintVisible by mutableStateOf(false)
        private set

    fun refreshChallengeLoopHintState(nowMs: Long = System.currentTimeMillis()) {
        val visible = challengeLoopDetector.shouldShowHint(currentEffectiveNetworkSignature(), nowMs)
        runUiSafeStateWrite { challengeLoopHintVisible = visible }
    }

    fun noteVerifyPassedForLoop(nowMs: Long = System.currentTimeMillis()) {
        challengeLoopDetector.noteVerifyPassed(nowMs)
        refreshChallengeLoopHintState(nowMs)
    }

    fun noteChallenge429ForLoop(nowMs: Long = System.currentTimeMillis(), background: Boolean = false): Boolean {
        val detected = challengeLoopDetector.noteChallenge429(nowMs, background)
        refreshChallengeLoopHintState(nowMs)
        return detected
    }

    fun currentChallengeLoopNetworkEnv(): ChallengeLoopNetworkEnv {
        val ech = EchRoutingPolicy.snapshot
        val hasSystemHttpProxy = !ech.upstreamFakeIpDetected &&
            ech.vpnActive &&
            !currentEffectiveNetworkSignature().startsWith("vpn|")
        return when {
            ech.upstreamFakeIpDetected -> ChallengeLoopNetworkEnv.SIDE_ROUTER_FAKE_IP
            hasSystemHttpProxy -> ChallengeLoopNetworkEnv.SYSTEM_PROXY
            ech.vpnActive -> ChallengeLoopNetworkEnv.LOCAL_VPN
            else -> ChallengeLoopNetworkEnv.DIRECT
        }
    }

    @Volatile
    var liveRuntimeMetaProvider: (() -> Triple<String, Int, String>)? = null

    @Volatile
    var tempCfBackupProvider: (() -> String?)? = null

    var verifyAttentionNeeded by mutableStateOf(false)
        private set

    const val TIMINGS_HARD_CHALLENGE_THRESHOLD = 3
    const val READING_SYNC_DISMISS_SNOOZE_MS = 30L * 60L * 1000L
    const val READING_SYNC_UNRESOLVED_VERIFY_SNOOZE_MS = 15L * 60L * 1000L

    /** 仅当 `POST /topics/timings` 连续遭遇硬挑战时点亮的非打断提示：绝不设置 `verifyAttentionNeeded`，不暂停后台读或聊天 */
    var readingSyncVerifyNeeded by mutableStateOf(false)
        private set

    internal fun syncVerifyAttentionFromCore(needed: Boolean) {
        runUiSafeStateWrite { verifyAttentionNeeded = needed }
    }

    internal fun syncReadingSyncVerifyFromCore(needed: Boolean) {
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun hasUnresolvedTimingsChallenge(): Boolean {
        val res = safeJniObject(
            "ug_net_reading_sync_status",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        return res["hasUnresolved"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    fun noteTimingsHardChallenge(
        carriedCf: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean {
        val res = safeJniObject(
            "ug_net_note_reading_sync_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("carriedCf", carriedCf?.let(::JsonPrimitive) ?: JsonNull)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
        return res["triggered"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    fun noteTimingsHealthy() {
        val res = safeJniObject(
            "ug_net_note_reading_sync_healthy",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun dismissReadingSyncVerifyHint(
        carriedCf: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ) {
        val res = safeJniObject(
            "ug_net_dismiss_reading_sync_hint",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("carriedCf", carriedCf?.let(::JsonPrimitive) ?: JsonNull)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun armReadingSyncForceVerify() {
        val res = safeJniObject(
            "ug_net_arm_reading_sync_force_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun onVerificationFinishedWithoutPass(nowMs: Long = System.currentTimeMillis()) {
        val res = safeJniObject(
            "ug_net_on_verify_finished_without_pass",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("netSig", currentEffectiveNetworkSignature())
                put("nowMs", nowMs)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    fun consumeForceRefreshClearanceOnNextManualVerify(): Boolean =
        safeJniBool(
            "ug_net_consume_reading_sync_force_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )

    fun resetReadingSyncChallengeState(clearDismiss: Boolean = true) {
        val res = safeJniObject(
            "ug_net_reset_reading_sync_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("clearDismiss", clearDismiss)
            }
        )
        val needed = res["readingSyncVerifyNeeded"]?.jsonPrimitive?.booleanOrNull ?: false
        runUiSafeStateWrite { readingSyncVerifyNeeded = needed }
    }

    var pendingInteractiveVerifyFromBackground: Boolean
        get() = status()["pendingInteractiveVerifyFromBackground"]?.jsonPrimitive?.booleanOrNull ?: false
        set(value) {
            safeJniVoid(
                "ug_net_set_pending_interactive_bg",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("pending", value)
                }
            )
        }

    @Volatile
    var onClearVerifyUiIndicators: (() -> Unit)? = null

    @Volatile
    var onClearStaleConnectionStage: (() -> Unit)? = null

    fun updateVerifyAttentionNeeded(needed: Boolean) {
        safeJniVoid(
            "ug_net_set_verify_attention",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("needed", needed)
            }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = needed }
    }

    fun isNoRetryAfterChallenge429(
        status: Int,
        rawBody: String?,
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_is_no_retry_after_challenge_429",
        buildJsonObject {
            put("status", status)
            put("rawBody", rawBody?.let(::JsonPrimitive) ?: JsonNull)
            put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", nowMs)
        }
    )

    fun effectiveGlobalChallenge429CooldownMs(
        classifierRemainingMs: Long,
        sessionHits: Int,
        missingClearanceColdChallenge: Boolean
    ): Long = safeJniLong(
        "ug_effective_global_challenge_429_cooldown_ms",
        buildJsonObject {
            put("classifierRemainingMs", classifierRemainingMs)
            put("sessionHits", sessionHits)
            put("missingClearanceColdChallenge", missingClearanceColdChallenge)
        },
        default = if (missingClearanceColdChallenge || sessionHits >= 2) classifierRemainingMs else minOf(classifierRemainingMs, FIRST_SOFT_CHALLENGE429_CROSS_OP_GUARD_MS)
    )

    fun handleForegroundChallenge429(
        status: Int,
        rawBody: String?,
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        nowMs: Long = System.currentTimeMillis(),
        operation: String? = "default",
        manualRetry: Boolean = true
    ): ForegroundChallenge429Action {
        val res = safeJniObject(
            "ug_net_fg_handle_challenge_429",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("status", status)
                put("rawBody", rawBody?.let(::JsonPrimitive) ?: JsonNull)
                put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
                put("operation", operation?.let(::JsonPrimitive) ?: JsonNull)
                put("manualRetry", manualRetry)
                put("requireChallengeHtml", true)
            }
        )
        if (res["kind"]?.jsonPrimitive?.contentOrNull != "backoff") {
            return ForegroundChallenge429Action.Ignore
        }
        val showHint = challengeLoopDetector.shouldShowHint(currentEffectiveNetworkSignature(), nowMs)
        runUiSafeStateWrite {
            challengeLoopHintVisible = showHint
            verifyAttentionNeeded = true
        }
        return ForegroundChallenge429Action.Backoff(res["cooldownMs"]?.jsonPrimitive?.longOrNull ?: 30_000L)
    }

    fun currentEffectiveNetworkSignature(): String =
        normalizeEffectiveNetworkSignature(liveRuntimeMetaProvider?.invoke()?.third.orEmpty()).ifBlank { "default" }

    fun recordUserDismissedVerify(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ) {
        safeJniVoid(
            "ug_net_record_user_dismiss_verify",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("networkSignature", networkSignature)
                put("nowMs", nowMs)
            }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = true }
    }

    fun isProactiveVerifySnoozed(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ): Boolean = safeJniBool(
        "ug_net_is_snoozed",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("networkSignature", networkSignature)
            put("nowMs", nowMs)
        }
    )

    fun proactiveVerifySnoozeRemainMs(
        networkSignature: String = currentEffectiveNetworkSignature(),
        nowMs: Long = System.currentTimeMillis()
    ): Long = safeJniLong(
        "ug_net_snooze_remain_ms",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("networkSignature", networkSignature)
            put("nowMs", nowMs)
        }
    )

    fun clearUserDismissedVerify() {
        safeJniVoid(
            "ug_net_clear_user_dismiss_verify",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    fun noteForegroundWriteChallenge() {
        safeJniVoid(
            "ug_net_set_fg_write_challenge",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("pending", true)
            }
        )
    }

    fun hasUnresolvedForegroundWriteChallenge(): Boolean =
        status()["hasUnresolvedForegroundWriteChallenge"]?.jsonPrimitive?.booleanOrNull ?: false

    fun clearVerifyAttentionAndSnooze() {
        val res = safeJniObject(
            "ug_net_clear_verify_attention_and_snooze",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = false }
        val verifyActive = res["verifyActive"]?.jsonPrimitive?.booleanOrNull ?: false
        val had = res["hadAttentionOrSnooze"]?.jsonPrimitive?.booleanOrNull ?: false
        if (!verifyActive) {
            if (had) {
                onClearVerifyUiIndicators?.invoke()
            } else {
                onClearStaleConnectionStage?.invoke()
            }
        }
    }

    fun clearVerifyAttentionUiPreservingSnooze() {
        val res = safeJniObject(
            "ug_net_clear_verify_attention_preserving_snooze",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
        runUiSafeStateWrite { verifyAttentionNeeded = false }
        val verifyActive = res["verifyActive"]?.jsonPrimitive?.booleanOrNull ?: false
        val hadAttention = res["hadAttention"]?.jsonPrimitive?.booleanOrNull ?: false
        if (!verifyActive) {
            onClearVerifyUiIndicators?.invoke()
            if (!hadAttention) {
                onClearStaleConnectionStage?.invoke()
            }
        }
    }

    @Volatile
    private var lastCoreTypingActivityNotifyMs: Long = 0L
    @Volatile
    private var lastCoreImeComposing: Boolean = false

    fun noteUserTyping(nowMs: Long = System.currentTimeMillis(), imeComposing: Boolean = false) {
        safeJniVoid(
            "ug_net_note_user_typing",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
                put("imeComposing", imeComposing)
            }
        )
        if (NativeLindoCoreBridge.isAsyncCoreStarted()) {
            val imeChanged = imeComposing != lastCoreImeComposing
            if (imeChanged || (nowMs - lastCoreTypingActivityNotifyMs) >= 800L) {
                lastCoreTypingActivityNotifyMs = nowMs
                lastCoreImeComposing = imeComposing
                NativeLindoCoreBridge.notifyUiActivity(
                    buildJsonObject {
                        put("composerOpen", true)
                        put("typingActive", true)
                        put("typingAtMs", nowMs)
                        put("imeComposing", imeComposing)
                    }.toString()
                )
            }
        }
    }

    fun setComposerOpenState(open: Boolean, nowMs: Long = System.currentTimeMillis()) {
        safeJniVoid(
            "ug_net_set_composer_open",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("open", open)
                put("nowMs", nowMs)
            }
        )
        if (NativeLindoCoreBridge.isAsyncCoreStarted()) {
            if (!open) {
                lastCoreImeComposing = false
            }
            NativeLindoCoreBridge.notifyUiActivity(
                buildJsonObject {
                    put("composerOpen", open)
                    if (!open) {
                        put("typingActive", false)
                        put("imeComposing", false)
                    }
                }.toString()
            )
        }
    }

    fun isUserActivelyTyping(
        nowMs: Long = System.currentTimeMillis(),
        latestDraftUpdatedAtMs: Long = 0L
    ): Boolean = safeJniBool(
        "ug_net_is_user_actively_typing",
        buildJsonObject {
            put("scope", ANDROID_SCOPE)
            put("nowMs", nowMs)
            put("latestDraftUpdatedAtMs", latestDraftUpdatedAtMs)
        }
    )

    fun consumePendingInteractiveVerify(): Boolean =
        safeJniBool(
            "ug_net_consume_pending_interactive_bg",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )

    fun isSessionCookieAllowedForProfileMigration(cookieName: String): Boolean =
        safeJniBool(
            "ug_is_session_cookie_allowed_migration",
            buildJsonObject { put("cookieName", cookieName) }
        )

    fun normalizeEffectiveNetworkSignature(rawSig: String): String =
        safeJniString(
            "ug_normalize_net_sig",
            buildJsonObject { put("rawSig", rawSig) },
            default = rawSig.trim()
        )

    fun extractPhysicalTransportSet(rawSig: String): String =
        safeJniString(
            "ug_extract_physical_transports",
            buildJsonObject { put("rawSig", rawSig) }
        )

    fun isCsrfInCooldown(nowMs: Long = System.currentTimeMillis()): Boolean =
        status(nowMs)["csrfInCooldown"]?.jsonPrimitive?.booleanOrNull ?: false

    fun noteCsrfRefreshFailed(nowMs: Long = System.currentTimeMillis(), cooldownMs: Long = 30_000L) {
        safeJniVoid(
            "ug_net_note_csrf_failed",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("nowMs", nowMs)
                put("cooldownMs", cooldownMs)
            }
        )
    }

    fun clearCsrfCooldown() {
        safeJniVoid(
            "ug_net_clear_csrf_cooldown",
            buildJsonObject { put("scope", ANDROID_SCOPE) }
        )
    }

    fun isLogoutExemptFromSessionRecovery(method: String, url: String): Boolean =
        safeJniBool(
            "ug_is_logout_exempt_recovery",
            buildJsonObject {
                put("method", method)
                put("url", url)
            }
        )

    fun shouldTriggerNearExpirySilentRefresh(
        ageSecs: Long?,
        activeFgRequests: Int,
        isVerifying: Boolean
    ): Boolean = safeJniBool(
        "ug_should_near_expiry_silent_refresh",
        buildJsonObject {
            put("ageSecs", ageSecs?.let(::JsonPrimitive) ?: JsonNull)
            put("activeFgRequests", activeFgRequests)
            put("isVerifying", isVerifying)
        }
    )

    fun buildHealthSnapshot(
        profileName: String = "default",
        webViewGeneration: Int = 0,
        networkSignature: String = "unknown",
        nowMs: Long = System.currentTimeMillis()
    ): NetworkHealthSnapshot {
        val vSnap = verifyCoordinator.snapshot(nowMs)
        return NetworkHealthSnapshot(
            profileName = profileName,
            webViewGeneration = webViewGeneration,
            networkSignature = networkSignature,
            hasHealthyCfClearance = CfClearanceAuthority.hasHealthyIncumbent(),
            cfClearanceAgeSecs = CfClearanceAuthority.ageSecs(nowMs),
            cfTotalRotations = CfClearanceAuthority.totalRotations,
            verifyActive = vSnap.active,
            verifyRound = vSnap.round,
            verifyConsecutiveFailures = vSnap.consecutiveFailures,
            verifyCooldownRemainMs = vSnap.cooldownRemainMs,
            verifyIneffectiveBreaker = vSnap.cooldownIsIneffective,
            apiRatePerSec = apiTokenBucket.currentRate(),
            api429Total = apiTokenBucket.total429s(),
            mediaRatePerSec = mediaTokenBucket.currentRate(),
            media429Total = mediaTokenBucket.total429s(),
            csrfInCooldown = isCsrfInCooldown(nowMs),
            recentChallenge429Count = challengeLoopDetector.recentChallenge429Count(nowMs),
            lastPassAgeSecs = challengeLoopDetector.lastPassAgeSecs(nowMs)
        )
    }

    internal fun parseLocalServerRetryAfterMillis(
        retryAfterHeader: String?,
        rateLimitResetHeader: String?,
        bodyText: String?,
        nowMs: Long
    ): Long? {
        val maxWaitMs = 604_800_000L
        retryAfterHeader?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
            raw.toDoubleOrNull()?.let { secs ->
                if (secs > 0.0) return (kotlin.math.ceil(secs).toLong() * 1_000L).coerceIn(1_000L, maxWaitMs)
            }
            val parsedDateMs = runCatching {
                val fmt = java.text.SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss z", java.util.Locale.US)
                fmt.timeZone = java.util.TimeZone.getTimeZone("GMT")
                fmt.parse(raw)?.time
            }.getOrNull()
            if (parsedDateMs != null && parsedDateMs > nowMs) {
                return (parsedDateMs - nowMs).coerceIn(1_000L, maxWaitMs)
            }
        }
        rateLimitResetHeader?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
            raw.toLongOrNull()?.let { v ->
                if (v > 0L) {
                    val deltaMs = when {
                        v >= 1_000_000_000_000L -> v - nowMs
                        v >= 1_000_000_000L -> (v * 1_000L) - nowMs
                        else -> v * 1_000L
                    }
                    if (deltaMs > 0L) return deltaMs.coerceIn(1_000L, maxWaitMs)
                }
            }
        }
        bodyText?.trim()?.takeIf { it.startsWith("{") }?.let { b ->
            val m = Regex(""""(?:wait_seconds|time_left|retry_after)"\s*:\s*([0-9]+(?:\.[0-9]+)?)""").find(b)
            m?.groupValues?.getOrNull(1)?.toDoubleOrNull()?.let { secs ->
                if (secs > 0.0) return (kotlin.math.ceil(secs).toLong() * 1_000L).coerceIn(1_000L, maxWaitMs)
            }
        }
        return null
    }

    fun parseRetryAfterMillis(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long {
        if (!NativeLindoCoreBridge.loaded) {
            return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs) ?: 4_000L
        }
        return safeJniLong(
            "ug_parse_retry_after_ms",
            buildJsonObject {
                put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                put("bodyText", bodyText?.let(::JsonPrimitive) ?: JsonNull)
                put("nowMs", nowMs)
            },
            default = parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs) ?: 4_000L
        )
    }

    internal fun effectiveRetryAfter(
        status: Int,
        retryAfter: String,
        rateLimitReset: String,
        nowMs: Long = System.currentTimeMillis()
    ): String = safeJniString(
        "ug_effective_retry_after",
        buildJsonObject {
            put("status", status)
            put("retryAfter", retryAfter)
            put("rateLimitReset", rateLimitReset)
            put("nowMs", nowMs)
        },
        default = retryAfter
    )

    internal fun serverRetryAfterMillisWith(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis(),
        syncCall: (String, JsonObject) -> JsonElement?
    ): Long? {
        val raw = runCatching {
            syncCall(
                "ug_server_retry_after_ms",
                buildJsonObject {
                    put("retryAfterHeader", retryAfterHeader?.let(::JsonPrimitive) ?: JsonNull)
                    put("rateLimitResetHeader", rateLimitResetHeader?.let(::JsonPrimitive) ?: JsonNull)
                    put("bodyText", bodyText?.let(::JsonPrimitive) ?: JsonNull)
                    put("nowMs", nowMs)
                }
            )
        }.getOrNull() ?: return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
        if (raw is JsonNull) return null
        return (raw as? JsonPrimitive)?.longOrNull
            ?: parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
    }

    fun serverRetryAfterMillis(
        retryAfterHeader: String? = null,
        rateLimitResetHeader: String? = null,
        bodyText: String? = null,
        nowMs: Long = System.currentTimeMillis()
    ): Long? {
        if (!NativeLindoCoreBridge.loaded) {
            return parseLocalServerRetryAfterMillis(retryAfterHeader, rateLimitResetHeader, bodyText, nowMs)
        }
        return serverRetryAfterMillisWith(
            retryAfterHeader = retryAfterHeader,
            rateLimitResetHeader = rateLimitResetHeader,
            bodyText = bodyText,
            nowMs = nowMs,
            syncCall = { cmd, args -> NativeLindoCoreBridge.callSync(cmd, args) }
        )
    }

    fun resetOnNetworkChange() {
        safeJniVoid(
            "ug_net_reset_on_network_change",
            buildJsonObject {
                put("scope", ANDROID_SCOPE)
                put("keepRateLimit", true)
                put("resetCfAuth", true)
            }
        )
        runUiSafeStateWrite {
            challengeLoopHintVisible = false
            readingSyncVerifyNeeded = false
        }
    }

    fun resetForTesting() {
        synchronized(verifyCoordinator) {
            clearVerifyAttentionAndSnooze()
            verifyCoordinator.resetForTesting()
            safeJniVoid(
                "ug_net_reset_for_testing",
                buildJsonObject {
                    put("scope", ANDROID_SCOPE)
                    put("resetCfAuth", false)
                }
            )
            priorityGate.resetForTesting()
        }
        runUiSafeStateWrite {
            challengeLoopHintVisible = false
            verifyAttentionNeeded = false
            readingSyncVerifyNeeded = false
        }
        onClearVerifyUiIndicators?.invoke()
    }
}
