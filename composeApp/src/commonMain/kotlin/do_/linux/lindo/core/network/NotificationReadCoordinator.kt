package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.model.UserNotificationItem
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * Thin thread-safe Kotlin facade over `crates/lindo-core`'s canonical `NotificationReadCoordinatorState`.
 */
object NotificationReadCoordinator {
    private val POST_FLOOR_READABLE_TYPES = setOf(1, 2, 3, 6, 7, 9, 15, 17, 36, 37, 38, 801, 802)

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    fun isAutoReadableByTopicFloor(item: UserNotificationItem): Boolean =
        item.topicId > 0 &&
            item.postNumber > 0 &&
            item.count <= 1 &&
            item.notificationType in POST_FLOOR_READABLE_TYPES

    private fun persistFromNative(obj: JsonObject) {
        if (obj["changed"]?.jsonPrimitive?.booleanOrNull == true) {
            val exported = obj["exported"]?.jsonPrimitive?.contentOrNull.orEmpty()
            runCatching { onPersist?.invoke(exported) }
        }
    }

    fun ensureOwner(username: String?) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_ensure_owner",
            buildJsonObject {
                put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                put("scope", "android")
            }
        )
        if (res["changed"]?.jsonPrimitive?.booleanOrNull == true) {
            forumUnread.reset()
        }
        persistFromNative(res)
    }

    fun acknowledgeSingleRead(id: Int, wasUnreadOnServer: Boolean = true): Boolean {
        if (id <= 0) return false
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_ack_single",
            buildJsonObject {
                put("id", id)
                put("wasUnreadOnServer", wasUnreadOnServer)
            }
        )
        persistFromNative(res)
        return res["added"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    fun acknowledgeAllRead(knownIds: Collection<Int> = emptyList()) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_ack_all",
            buildJsonObject {
                put("knownIds", buildJsonArray { knownIds.forEach { add(JsonPrimitive(it)) } })
            }
        )
        persistFromNative(res)
    }

    fun onServerMarkReadConfirmed(id: Int) {
        if (id <= 0) return
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_confirm_server",
            buildJsonObject { put("id", id) }
        )
        persistFromNative(res)
    }

    fun discardPendingId(id: Int) {
        if (id <= 0) return
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_discard_pending",
            buildJsonObject { put("id", id) }
        )
        persistFromNative(res)
    }

    fun overlayNotifications(
        items: List<UserNotificationItem>,
        fromAuthoritativeServerPayload: Boolean = true,
        isAuthoritativePageZero: Boolean = false,
        pageSizeLimit: Int = 60,
        confirmedFloorForTopic: (Int) -> Int
    ): List<UserNotificationItem> {
        val res = NativeLindoCoreBridge.callSyncObject(
            "notif_read_overlay",
            buildJsonObject {
                put("fromAuthoritativeServerPayload", fromAuthoritativeServerPayload)
                put("isAuthoritativePageZero", isAuthoritativePageZero)
                put("pageSizeLimit", pageSizeLimit)
                put(
                    "items",
                    buildJsonArray {
                        for (item in items) {
                            add(
                                buildJsonObject {
                                    put("id", item.id)
                                    put("notificationType", item.notificationType)
                                    put("read", item.read)
                                    put("topicId", item.topicId)
                                    put("postNumber", item.postNumber)
                                    put("count", item.count)
                                    put(
                                        "confirmedTopicFloor",
                                        if (!item.read && isAutoReadableByTopicFloor(item)) confirmedFloorForTopic(item.topicId) else 0
                                    )
                                }
                            )
                        }
                    }
                )
            }
        )
        persistFromNative(res)
        val flags = res["readFlags"]?.jsonArray ?: return items
        return items.mapIndexed { idx, item ->
            val nextRead = flags.getOrNull(idx)?.jsonPrimitive?.booleanOrNull ?: item.read
            if (nextRead && !item.read) item.copy(read = true) else item
        }
    }

    fun adjustExternalServerUnreadCount(serverReportedUnread: Int): Int =
        NativeLindoCoreBridge.callSyncInt(
            "notif_read_adjust_unread",
            buildJsonObject { put("serverReportedUnread", serverReportedUnread) }
        )

    fun snapshotPendingIds(): List<Int> =
        NativeLindoCoreBridge.callSyncArray("notif_read_snapshot_pending")
            .mapNotNull { it.jsonPrimitive.intOrNull }

    fun isLocallyRead(id: Int): Boolean {
        if (id <= 0) return false
        return NativeLindoCoreBridge.callSyncBool(
            "notif_read_is_locally_read",
            buildJsonObject { put("id", id) }
        )
    }

    fun filterLocallyReadIds(ids: Collection<Int>): Set<Int> {
        if (ids.isEmpty()) return emptySet()
        val uniquePositive = LinkedHashSet<Int>(ids.size)
        for (id in ids) {
            if (id > 0) uniquePositive.add(id)
        }
        if (uniquePositive.isEmpty()) return emptySet()
        val arr = NativeLindoCoreBridge.callSyncArray(
            "notif_read_filter_locally_read",
            buildJsonObject {
                put("ids", buildJsonArray { uniquePositive.forEach { add(JsonPrimitive(it)) } })
            }
        )
        if (arr.isEmpty()) return emptySet()
        return buildSet(arr.size) {
            for (el in arr) {
                el.jsonPrimitive.intOrNull?.let(::add)
            }
        }
    }

    fun resolveAuthoritativeUnreadCount(
        pageZeroItems: List<UserNotificationItem>,
        previousCachedCount: Int,
        pageSizeLimit: Int = 60
    ): Int = NativeLindoCoreBridge.callSyncInt(
        "notif_read_resolve_unread",
        buildJsonObject {
            put(
                "items",
                buildJsonArray {
                    for (item in pageZeroItems) {
                        add(
                            buildJsonObject {
                                put("read", item.read)
                                put("isPrivateMessage", item.isPrivateMessage)
                            }
                        )
                    }
                }
            )
            put("previousCachedCount", previousCachedCount)
            put("pageSizeLimit", pageSizeLimit)
        }
    )

    fun export(): String = NativeLindoCoreBridge.callSyncString("notif_read_export")

    fun restore(encoded: String?) {
        forumUnread.reset()
        NativeLindoCoreBridge.requireCallSync(
            "notif_read_restore",
            buildJsonObject {
                put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull)
                put("scope", "android")
            }
        )
    }

    fun clear(persist: Boolean = false) {
        forumUnread.reset()
        NativeLindoCoreBridge.requireCallSync(
            "notif_read_clear",
            buildJsonObject {
                put("persist", persist)
                put("scope", "android")
            }
        )
        if (persist) {
            runCatching { onPersist?.invoke("") }
        }
    }
}
