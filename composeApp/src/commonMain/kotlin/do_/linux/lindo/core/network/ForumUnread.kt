package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.model.TopicSummary
import do_.linux.lindo.core.model.UserNotificationItem
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

internal data class ForumCounts(val notifications: Int, val privateMessages: Int) {
    val total: Int get() = (notifications.toLong() + privateMessages).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
}

/**
 * A PM thread can appear in both the inbox and several forum notifications. Chat has its own receipts.
 * State transitions are delegated to `crates/lindo-core` (`ug_forum_unread_*`) while retaining the
 * reactive `MutableStateFlow<ForumCounts?>` facade for Compose / Android callers.
 */
internal class ForumUnread(
    private val useScopeSingleton: Boolean = false,
    private val onChange: (Int) -> Unit = {}
) {
    @Volatile
    private var handleId: Long = createNativeHandle()
    private val stateLock = Any()

    private fun createNativeHandle(): Long = if (useScopeSingleton || !NativeLindoCoreBridge.loaded) {
        0L
    } else {
        runCatching { NativeLindoCoreBridge.callSyncLong("ug_forum_unread_create") }.getOrDefault(0L)
    }
    @Volatile private var closed: Boolean = false
    private val draining = java.util.concurrent.atomic.AtomicBoolean(false)
    private val state = MutableStateFlow<ForumCounts?>(null)
    val counts = state.asStateFlow()
    private var latestVersion: Long = 0L
    private var versionOffset: Long = 0L
    private var pendingPublishVersion: Long = 0L
    private var publishedVersion: Long = 0L
    private var pendingNotifyVersion: Long = 0L
    private var lastNotifiedVersion: Long = 0L
    private var latestCounts: ForumCounts? = null
    private var cachedPageItems: List<UserNotificationItem>? = null
    private var cachedPagePrevious: Int = 0
    private var cachedInboxRows: List<TopicSummary>? = null
    private var cachedInboxComplete: Boolean = false
    private var cachedInboxFallback: Int = 0
    @Volatile var version = 0L
        private set

    private fun targetArgs(builder: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit = {}) =
        buildJsonObject {
            if (useScopeSingleton) {
                put("scope", "android")
            } else {
                put("handle", handleId)
            }
            builder()
        }

    fun close() {
        val shouldDestroy = synchronized(stateLock) {
            if (closed) false else {
                closed = true
                !useScopeSingleton && handleId > 0L
            }
        }
        if (shouldDestroy) {
            runCatching {
                NativeLindoCoreBridge.callSync("ug_forum_unread_destroy", buildJsonObject { put("handle", handleId) })
            }
        }
    }

    private fun drainPendingEmissions() {
        while (true) {
            if (!draining.compareAndSet(false, true)) return
            try {
                while (true) {
                    var doPublish = false
                    var snapshot: ForumCounts? = null
                    var doNotify = false
                    var notifyTotal = 0
                    synchronized(stateLock) {
                        if (pendingPublishVersion > publishedVersion) {
                            publishedVersion = pendingPublishVersion
                            snapshot = latestCounts
                            doPublish = true
                        }
                        if (pendingNotifyVersion > lastNotifiedVersion) {
                            lastNotifiedVersion = pendingNotifyVersion
                            val total = latestCounts?.total
                            if (total != null) {
                                notifyTotal = total
                                doNotify = true
                            }
                        }
                    }
                    if (!doPublish && !doNotify) break
                    if (doPublish) {
                        state.value = snapshot
                    }
                    if (doNotify) {
                        onChange(notifyTotal)
                    }
                }
            } finally {
                draining.set(false)
            }
            val stillPending = synchronized(stateLock) {
                pendingPublishVersion > publishedVersion || pendingNotifyVersion > lastNotifiedVersion
            }
            if (!stillPending) return
        }
    }

    private fun rehydrateHandleLocked(): Boolean {
        if (useScopeSingleton || closed || !NativeLindoCoreBridge.loaded) return false
        val nextHandle = createNativeHandle()
        if (nextHandle <= 0L) return false
        handleId = nextHandle
        // Preserve monotonic version numbering across handle re-creation so `nextVersion >= latestVersion`
        // never freezes unread badges when a long-lived handle is recreated after >256 LRU eviction.
        versionOffset = latestVersion
        val snap = latestCounts
        if (snap != null) {
            runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_forum_unread_on_summary",
                    targetArgs {
                        put("total", snap.total)
                        put("privateMessages", snap.privateMessages)
                    }
                )
            }
        }
        val pageItems = cachedPageItems
        if (pageItems != null) {
            runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_forum_unread_on_notifications",
                    targetArgs {
                        put("previous", cachedPagePrevious)
                        put(
                            "items",
                            buildJsonArray {
                                for (item in pageItems) {
                                    add(
                                        buildJsonObject {
                                            put("id", item.id)
                                            put("topicId", item.topicId)
                                            put("postNumber", item.postNumber)
                                            put("read", item.read)
                                            put("isPrivateMessage", item.isPrivateMessage)
                                        }
                                    )
                                }
                            }
                        )
                    }
                )
            }
        }
        val inboxRows = cachedInboxRows
        if (inboxRows != null) {
            runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_forum_unread_on_inbox",
                    targetArgs {
                        put("complete", cachedInboxComplete)
                        put("fallback", cachedInboxFallback)
                        put(
                            "rows",
                            buildJsonArray {
                                for (row in inboxRows) {
                                    add(
                                        buildJsonObject {
                                            put("id", row.id)
                                            put("unseen", row.unseen)
                                            put("unreadPosts", row.unreadPosts)
                                            put("highestPostNumber", row.highestPostNumber)
                                            put("postsCount", row.postsCount)
                                        }
                                    )
                                }
                            }
                        )
                    }
                )
            }
        }
        return true
    }

    private fun mutateAndPublish(
        cmd: String,
        argsBuilder: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit = {}
    ): Int {
        if (closed || !NativeLindoCoreBridge.loaded) return latestCounts?.total ?: 0
        var shouldDrain = false
        var resultTotal = 0
        // Leaf lock only around Rust JNI + monotonic snapshot tracking; NEVER hold across
        // MutableStateFlow.value or onChange() because StateFlow collectors dispatch onto
        // Compose's FlushCoroutineDispatcher (which may concurrently call readThrough()).
        synchronized(stateLock) {
            if (closed) {
                resultTotal = latestCounts?.total ?: 0
                return@synchronized
            }
            var res = runCatching { NativeLindoCoreBridge.callSyncObject(cmd, targetArgs(argsBuilder)) }.getOrNull()
            if ((res == null || res.isEmpty()) && !useScopeSingleton && rehydrateHandleLocked()) {
                res = runCatching { NativeLindoCoreBridge.callSyncObject(cmd, targetArgs(argsBuilder)) }.getOrNull()
            }
            if (res == null || res.isEmpty()) {
                resultTotal = latestCounts?.total ?: 0
                return@synchronized
            }
            val rawVersion = res["version"]?.jsonPrimitive?.longOrNull
            val nextVersion = if (rawVersion != null) versionOffset + rawVersion else (latestVersion + 1L)
            val hasValue = res["hasValue"]?.jsonPrimitive?.booleanOrNull ?: false
            val changed = res["changed"]?.jsonPrimitive?.booleanOrNull ?: false
            val next = if (!hasValue) {
                null
            } else {
                ForumCounts(
                    notifications = res["notifications"]?.jsonPrimitive?.intOrNull ?: 0,
                    privateMessages = res["privateMessages"]?.jsonPrimitive?.intOrNull ?: 0
                )
            }
            resultTotal = next?.total ?: 0
            if (nextVersion >= latestVersion) {
                latestVersion = nextVersion
                version = nextVersion
                if (changed || latestCounts != next) {
                    latestCounts = next
                    pendingPublishVersion += 1L
                    if (changed && next != null) {
                        pendingNotifyVersion = pendingPublishVersion
                    }
                    shouldDrain = true
                }
            }
        }
        if (shouldDrain) {
            drainPendingEmissions()
        }
        return resultTotal
    }

    fun reset() {
        synchronized(stateLock) {
            cachedPageItems = null
            cachedPagePrevious = 0
            cachedInboxRows = null
            cachedInboxComplete = false
            cachedInboxFallback = 0
        }
        mutateAndPublish("ug_forum_unread_clear")
    }

    // A profile can finish after a newer first page or a local read. Only use its
    // aggregate for categories without row-level evidence.
    fun session(total: Int, privateMessages: Int?): Int =
        mutateAndPublish("ug_forum_unread_on_summary") {
            put("total", total)
            put("privateMessages", privateMessages?.let(::JsonPrimitive) ?: JsonNull)
        }

    fun page(items: List<UserNotificationItem>, previous: Int): Int {
        synchronized(stateLock) {
            cachedPageItems = items.toList()
            cachedPagePrevious = previous
        }
        return mutateAndPublish("ug_forum_unread_on_notifications") {
            put("previous", previous)
            put(
                "items",
                buildJsonArray {
                    for (item in items) {
                        add(
                            buildJsonObject {
                                put("id", item.id)
                                put("topicId", item.topicId)
                                put("postNumber", item.postNumber)
                                put("read", item.read)
                                put("isPrivateMessage", item.isPrivateMessage)
                            }
                        )
                    }
                }
            )
        }
    }

    fun markNotificationsRead() {
        synchronized(stateLock) {
            cachedPageItems = cachedPageItems?.map { it.copy(read = true) }
        }
        mutateAndPublish("ug_forum_unread_mark_all_read")
    }

    fun inboxPage(rows: List<TopicSummary>, complete: Boolean, fallback: Int) {
        synchronized(stateLock) {
            cachedInboxRows = rows.toList()
            cachedInboxComplete = complete
            cachedInboxFallback = fallback
        }
        mutateAndPublish("ug_forum_unread_on_inbox") {
            put("complete", complete)
            put("fallback", fallback)
            put(
                "rows",
                buildJsonArray {
                    for (row in rows) {
                        add(
                            buildJsonObject {
                                put("id", row.id)
                                put("unseen", row.unseen)
                                put("unreadPosts", row.unreadPosts)
                                put("highestPostNumber", row.highestPostNumber)
                                put("postsCount", row.postsCount)
                            }
                        )
                    }
                }
            )
        }
    }

    fun readThrough(topicId: Int, floor: Int) {
        mutateAndPublish("ug_forum_unread_mark_topic_read") {
            put("topicId", topicId)
            put("floor", floor)
        }
    }

    fun readOne(fallback: Int) {
        mutateAndPublish("ug_forum_unread_mark_notification_read") {
            put("fallback", fallback)
        }
    }
}

internal val forumUnread = ForumUnread(useScopeSingleton = true) { UserApiKeyAuthManager.updateCachedUnreadNotifications(it) }
