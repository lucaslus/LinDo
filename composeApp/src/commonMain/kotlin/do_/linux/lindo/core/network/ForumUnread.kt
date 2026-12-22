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
    private val handleId: Long = if (useScopeSingleton) {
        0L
    } else {
        NativeLindoCoreBridge.callSyncLong("ug_forum_unread_create")
    }
    private val stateLock = Any()
    private val notifyLock = Any()
    private val state = MutableStateFlow<ForumCounts?>(null)
    val counts = state.asStateFlow()
    private var latestVersion: Long = 0L
    private var pendingNotifyVersion: Long = 0L
    private var lastNotifiedVersion: Long = 0L
    private var latestCounts: ForumCounts? = null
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
        if (!useScopeSingleton && handleId > 0L) {
            runCatching {
                NativeLindoCoreBridge.callSync("ug_forum_unread_destroy", buildJsonObject { put("handle", handleId) })
            }
        }
    }

    private fun mutateAndPublish(cmd: String, args: JsonObject): Int {
        var shouldPublish = false
        var shouldNotify = false
        var resultTotal = 0
        // Leaf lock only around Rust JNI + monotonic snapshot tracking; NEVER hold across
        // MutableStateFlow.value or onChange() because StateFlow collectors dispatch onto
        // Compose's FlushCoroutineDispatcher (which may concurrently call readThrough()).
        synchronized(stateLock) {
            val res = NativeLindoCoreBridge.callSyncObject(cmd, args)
            val nextVersion = res["version"]?.jsonPrimitive?.longOrNull ?: version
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
                    shouldPublish = true
                    if (changed && next != null) {
                        pendingNotifyVersion = maxOf(pendingNotifyVersion + 1L, nextVersion)
                        shouldNotify = true
                    }
                }
            }
        }
        if (shouldPublish) {
            val snapshotToPublish = synchronized(stateLock) { latestCounts }
            state.value = snapshotToPublish
            if (shouldNotify) {
                synchronized(notifyLock) {
                    val totalToEmit = synchronized(stateLock) {
                        if (pendingNotifyVersion > lastNotifiedVersion) {
                            lastNotifiedVersion = pendingNotifyVersion
                            latestCounts?.total
                        } else {
                            null
                        }
                    }
                    totalToEmit?.let(onChange)
                }
            }
        }
        return resultTotal
    }

    fun reset() {
        mutateAndPublish("ug_forum_unread_clear", targetArgs())
    }

    // A profile can finish after a newer first page or a local read. Only use its
    // aggregate for categories without row-level evidence.
    fun session(total: Int, privateMessages: Int?): Int =
        mutateAndPublish(
            "ug_forum_unread_on_summary",
            targetArgs {
                put("total", total)
                put("privateMessages", privateMessages?.let(::JsonPrimitive) ?: JsonNull)
            }
        )

    fun page(items: List<UserNotificationItem>, previous: Int): Int =
        mutateAndPublish(
            "ug_forum_unread_on_notifications",
            targetArgs {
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
        )

    fun markNotificationsRead() {
        mutateAndPublish("ug_forum_unread_mark_all_read", targetArgs())
    }

    fun inboxPage(rows: List<TopicSummary>, complete: Boolean, fallback: Int) {
        mutateAndPublish(
            "ug_forum_unread_on_inbox",
            targetArgs {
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
        )
    }

    fun readThrough(topicId: Int, floor: Int) {
        mutateAndPublish(
            "ug_forum_unread_mark_topic_read",
            targetArgs {
                put("topicId", topicId)
                put("floor", floor)
            }
        )
    }

    fun readOne(fallback: Int) {
        mutateAndPublish(
            "ug_forum_unread_mark_notification_read",
            targetArgs {
                put("fallback", fallback)
            }
        )
    }
}

internal val forumUnread = ForumUnread(useScopeSingleton = true) { UserApiKeyAuthManager.updateCachedUnreadNotifications(it) }
