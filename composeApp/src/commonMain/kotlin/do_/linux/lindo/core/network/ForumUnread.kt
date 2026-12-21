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
internal class ForumUnread(private val onChange: (Int) -> Unit = {}) {
    private val handleId: Long = NativeLindoCoreBridge.callSyncLong("ug_forum_unread_create")
    private val state = MutableStateFlow<ForumCounts?>(null)
    val counts = state.asStateFlow()
    @Volatile var version = 0L
        private set

    private fun applySnapshot(res: JsonObject): Int {
        version = res["version"]?.jsonPrimitive?.longOrNull ?: version
        val hasValue = res["hasValue"]?.jsonPrimitive?.booleanOrNull ?: false
        val changed = res["changed"]?.jsonPrimitive?.booleanOrNull ?: false
        if (!hasValue) {
            state.value = null
            return 0
        }
        val next = ForumCounts(
            notifications = res["notifications"]?.jsonPrimitive?.intOrNull ?: 0,
            privateMessages = res["privateMessages"]?.jsonPrimitive?.intOrNull ?: 0
        )
        if (changed || state.value != next) {
            state.value = next
            if (changed) {
                onChange(next.total)
            }
        }
        return next.total
    }

    @Synchronized fun reset() {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_clear",
            buildJsonObject { put("handle", handleId) }
        )
        applySnapshot(res)
    }

    // A profile can finish after a newer first page or a local read. Only use its
    // aggregate for categories without row-level evidence.
    @Synchronized fun session(total: Int, privateMessages: Int?): Int {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_on_summary",
            buildJsonObject {
                put("handle", handleId)
                put("total", total)
                put("privateMessages", privateMessages?.let(::JsonPrimitive) ?: JsonNull)
            }
        )
        return applySnapshot(res)
    }

    @Synchronized fun page(items: List<UserNotificationItem>, previous: Int): Int {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_on_notifications",
            buildJsonObject {
                put("handle", handleId)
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
        return applySnapshot(res)
    }

    @Synchronized fun markNotificationsRead() {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_mark_all_read",
            buildJsonObject { put("handle", handleId) }
        )
        applySnapshot(res)
    }

    @Synchronized fun inboxPage(rows: List<TopicSummary>, complete: Boolean, fallback: Int) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_on_inbox",
            buildJsonObject {
                put("handle", handleId)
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
        applySnapshot(res)
    }

    @Synchronized fun readThrough(topicId: Int, floor: Int) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_mark_topic_read",
            buildJsonObject {
                put("handle", handleId)
                put("topicId", topicId)
                put("floor", floor)
            }
        )
        applySnapshot(res)
    }

    @Synchronized fun readOne(fallback: Int) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_forum_unread_mark_notification_read",
            buildJsonObject {
                put("handle", handleId)
                put("fallback", fallback)
            }
        )
        applySnapshot(res)
    }
}

internal val forumUnread = ForumUnread { UserApiKeyAuthManager.updateCachedUnreadNotifications(it) }
