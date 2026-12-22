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

    @Synchronized
    fun ensureOwner(username: String?) {
        if (!NativeLindoCoreBridge.loaded) return
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "notif_read_ensure_owner",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                    put("scope", "android")
                }
            )
        }.getOrNull() ?: return
        if (res["changed"]?.jsonPrimitive?.booleanOrNull == true) {
            forumUnread.reset()
        }
        persistFromNative(res)
    }

    @Synchronized
    fun acknowledgeSingleRead(id: Int, wasUnreadOnServer: Boolean = true): Boolean {
        if (id <= 0 || !NativeLindoCoreBridge.loaded) return false
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "notif_read_ack_single",
                buildJsonObject {
                    put("id", id)
                    put("wasUnreadOnServer", wasUnreadOnServer)
                }
            )
        }.getOrNull() ?: return false
        persistFromNative(res)
        return res["added"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    @Synchronized
    fun acknowledgeAllRead(knownIds: Collection<Int> = emptyList()) {
        if (!NativeLindoCoreBridge.loaded) return
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "notif_read_ack_all",
                buildJsonObject {
                    put("knownIds", buildJsonArray { knownIds.forEach { add(JsonPrimitive(it)) } })
                }
            )
        }.getOrNull() ?: return
        persistFromNative(res)
    }

    @Synchronized
    fun onServerMarkReadConfirmed(id: Int) {
        if (id <= 0 || !NativeLindoCoreBridge.loaded) return
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "notif_read_confirm_server",
                buildJsonObject { put("id", id) }
            )
        }.getOrNull() ?: return
        persistFromNative(res)
    }

    @Synchronized
    fun discardPendingId(id: Int) {
        if (id <= 0 || !NativeLindoCoreBridge.loaded) return
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
                "notif_read_discard_pending",
                buildJsonObject { put("id", id) }
            )
        }.getOrNull() ?: return
        persistFromNative(res)
    }

    @Synchronized
    fun overlayNotifications(
        items: List<UserNotificationItem>,
        fromAuthoritativeServerPayload: Boolean = true,
        isAuthoritativePageZero: Boolean = false,
        pageSizeLimit: Int = 60,
        confirmedFloorForTopic: (Int) -> Int
    ): List<UserNotificationItem> {
        if (!NativeLindoCoreBridge.loaded) return items
        val res = runCatching {
            NativeLindoCoreBridge.callSyncObject(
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
        }.getOrNull() ?: return items
        persistFromNative(res)
        val flags = res["readFlags"]?.jsonArray ?: return items
        return items.mapIndexed { idx, item ->
            val nextRead = flags.getOrNull(idx)?.jsonPrimitive?.booleanOrNull ?: item.read
            if (nextRead && !item.read) item.copy(read = true) else item
        }
    }

    fun adjustExternalServerUnreadCount(serverReportedUnread: Int): Int {
        if (!NativeLindoCoreBridge.loaded) return serverReportedUnread.coerceAtLeast(0)
        return runCatching {
            NativeLindoCoreBridge.callSyncInt(
                "notif_read_adjust_unread",
                buildJsonObject { put("serverReportedUnread", serverReportedUnread) }
            )
        }.getOrDefault(serverReportedUnread.coerceAtLeast(0))
    }

    fun snapshotPendingIds(): List<Int> {
        if (!NativeLindoCoreBridge.loaded) return emptyList()
        return runCatching {
            NativeLindoCoreBridge.callSyncArray("notif_read_snapshot_pending")
                .mapNotNull { it.jsonPrimitive.intOrNull }
        }.getOrDefault(emptyList())
    }

    fun isLocallyRead(id: Int): Boolean {
        if (id <= 0 || !NativeLindoCoreBridge.loaded) return false
        return runCatching {
            NativeLindoCoreBridge.callSyncBool(
                "notif_read_is_locally_read",
                buildJsonObject { put("id", id) }
            )
        }.getOrDefault(false)
    }

    fun filterLocallyReadIds(ids: Collection<Int>): Set<Int> {
        if (ids.isEmpty() || !NativeLindoCoreBridge.loaded) return emptySet()
        val uniquePositive = LinkedHashSet<Int>(ids.size)
        for (id in ids) {
            if (id > 0) uniquePositive.add(id)
        }
        if (uniquePositive.isEmpty()) return emptySet()
        val arr = runCatching {
            NativeLindoCoreBridge.callSyncArray(
                "notif_read_filter_locally_read",
                buildJsonObject {
                    put("ids", buildJsonArray { uniquePositive.forEach { add(JsonPrimitive(it)) } })
                }
            )
        }.getOrNull() ?: return emptySet()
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
    ): Int {
        if (!NativeLindoCoreBridge.loaded) return previousCachedCount.coerceAtLeast(0)
        return runCatching {
            NativeLindoCoreBridge.callSyncInt(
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
        }.getOrDefault(previousCachedCount.coerceAtLeast(0))
    }

    fun export(): String {
        if (!NativeLindoCoreBridge.loaded) return ""
        return runCatching { NativeLindoCoreBridge.callSyncString("notif_read_export") }.getOrDefault("")
    }

    @Synchronized
    fun restore(encoded: String?) {
        if (NativeLindoCoreBridge.loaded) {
            runCatching {
                NativeLindoCoreBridge.callSync(
                    "notif_read_restore",
                    buildJsonObject {
                        put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull)
                        put("scope", "android")
                    }
                )
            }
        }
        forumUnread.reset()
    }

    @Synchronized
    fun clear(persist: Boolean = false) {
        if (NativeLindoCoreBridge.loaded) {
            runCatching {
                NativeLindoCoreBridge.callSync(
                    "notif_read_clear",
                    buildJsonObject {
                        put("persist", persist)
                        put("scope", "android")
                    }
                )
            }
        }
        forumUnread.reset()
        if (persist) {
            runCatching { onPersist?.invoke("") }
        }
    }
}
