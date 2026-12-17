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
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * 通知已读状态权威协调器：
 * - 维护当前登录会话内的本地已读账本 (`locallyReadIds`)、待确认回写队列 (`pendingMarkReadIds`)
 *   与服务端尚未核销的本地已读集合 (`unconfirmedOverlaidIds`)，支持跨进程持久化，
 *   防止进入帖子跳转时序竞争、后台 `/notifications.json` / `/session/current.json` / `MessageBus`
 *   轮询或重启 App 把已点开的通知与底部红点回滚为未读；
 * - 严格区分“原始服务端回包覆盖”与“本地缓存二次读取覆盖”，杜绝本地已覆盖的 `read=true` 误删 `pendingMarkReadIds`；
 * - 将话题实测已读楼层 (`confirmedFloorForTopic`) 自动映射到同一话题下楼层已覆盖的通知；
 * - 修正 60 条分页导致的 `maxOf` 未读数粘滞缺陷：只要第 0 页存在任何已读通知 (`pageUnread < items.size`)
 *   或总数不足一页，即以当前页精确未读数为准。
 */
object NotificationReadCoordinator {
    private const val FORMAT_VERSION = "v1"
    private const val MAX_TRACKED_IDS = 1_000
    private const val MAX_PENDING_IDS = 500
    private const val PERSIST_TRACKED_CAP = 300
    private const val PERSIST_PENDING_CAP = 150
    private val POST_FLOOR_READABLE_TYPES = setOf(1, 2, 3, 6, 9, 15, 17, 36, 37, 38, 801, 802)

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    fun isAutoReadableByTopicFloor(item: UserNotificationItem): Boolean =
        item.topicId > 0 &&
            item.postNumber > 0 &&
            item.count <= 1 &&
            item.notificationType in POST_FLOOR_READABLE_TYPES

    private var ownerUsername: String = ""
    private val locallyReadIds = LinkedHashSet<Int>()
    private val pendingMarkReadIds = LinkedHashSet<Int>()
    private val unconfirmedOverlaidIds = LinkedHashSet<Int>()

    private fun cleanOwner(username: String?): String =
        username?.trim()?.lowercase()?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }.orEmpty()

    private fun persistFromNative(obj: JsonObject?) {
        if (obj == null) return
        if (obj["changed"]?.jsonPrimitive?.booleanOrNull == true) {
            val exported = obj["exported"]?.jsonPrimitive?.contentOrNull.orEmpty()
            runCatching { onPersist?.invoke(exported) }
        }
    }

    @Synchronized
    fun ensureOwner(username: String?) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "notif_read_ensure_owner",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        val clean = cleanOwner(username)
        if (clean.isEmpty()) return
        if (ownerUsername.isNotEmpty() && ownerUsername != clean) {
            locallyReadIds.clear()
            pendingMarkReadIds.clear()
            unconfirmedOverlaidIds.clear()
            ownerUsername = clean
            persistNowLocked()
            return
        }
        ownerUsername = clean
    }

    @Synchronized
    fun acknowledgeSingleRead(id: Int, wasUnreadOnServer: Boolean = true): Boolean {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "notif_read_ack_single",
                buildJsonObject {
                    put("id", id)
                    put("wasUnreadOnServer", wasUnreadOnServer)
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return res["added"]?.jsonPrimitive?.booleanOrNull ?: false
            }
        }
        if (id <= 0) return false
        val added = addBounded(locallyReadIds, id, MAX_TRACKED_IDS)
        val pendingChanged = addBounded(pendingMarkReadIds, id, MAX_PENDING_IDS)
        var unconfirmedChanged = false
        if (wasUnreadOnServer) {
            unconfirmedChanged = addBounded(unconfirmedOverlaidIds, id, MAX_PENDING_IDS)
        }
        if (added || pendingChanged || unconfirmedChanged) {
            persistNowLocked()
        }
        return added
    }

    @Synchronized
    fun acknowledgeAllRead(knownIds: Collection<Int> = emptyList()) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "notif_read_ack_all",
                buildJsonObject {
                    put("knownIds", buildJsonArray { knownIds.forEach { add(JsonPrimitive(it)) } })
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        var changed = pendingMarkReadIds.isNotEmpty() || unconfirmedOverlaidIds.isNotEmpty()
        for (id in knownIds) {
            if (id > 0 && addBounded(locallyReadIds, id, MAX_TRACKED_IDS)) {
                changed = true
            }
        }
        pendingMarkReadIds.clear()
        unconfirmedOverlaidIds.clear()
        if (changed) {
            persistNowLocked()
        }
    }

    @Synchronized
    fun onServerMarkReadConfirmed(id: Int) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "notif_read_confirm_server",
                buildJsonObject { put("id", id) }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        if (id <= 0) return
        val removedPending = pendingMarkReadIds.remove(id)
        val removedUnconfirmed = unconfirmedOverlaidIds.remove(id)
        val addedLocal = addBounded(locallyReadIds, id, MAX_TRACKED_IDS)
        if (removedPending || removedUnconfirmed || addedLocal) {
            persistNowLocked()
        }
    }

    @Synchronized
    fun discardPendingId(id: Int) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "notif_read_discard_pending",
                buildJsonObject { put("id", id) }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        if (id <= 0) return
        val removedPending = pendingMarkReadIds.remove(id)
        val removedUnconfirmed = unconfirmedOverlaidIds.remove(id)
        if (removedPending || removedUnconfirmed) {
            persistNowLocked()
        }
    }

    @Synchronized
    fun overlayNotifications(
        items: List<UserNotificationItem>,
        fromAuthoritativeServerPayload: Boolean = true,
        isAuthoritativePageZero: Boolean = false,
        pageSizeLimit: Int = 60,
        confirmedFloorForTopic: (Int) -> Int
    ): List<UserNotificationItem> {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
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
                                            if (!item.read && item.topicId > 0) confirmedFloorForTopic(item.topicId) else 0
                                        )
                                    }
                                )
                            }
                        }
                    )
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                val flags = res["readFlags"]?.jsonArray
                if (flags != null && flags.size == items.size) {
                    return items.mapIndexed { idx, item ->
                        val nextRead = flags[idx].jsonPrimitive.booleanOrNull ?: item.read
                        if (nextRead && !item.read) item.copy(read = true) else item
                    }
                }
            }
        }
        if (items.isEmpty()) {
            if (fromAuthoritativeServerPayload && isAuthoritativePageZero && unconfirmedOverlaidIds.isNotEmpty()) {
                unconfirmedOverlaidIds.clear()
                persistNowLocked()
            }
            return items
        }
        var changed = false
        if (fromAuthoritativeServerPayload && isAuthoritativePageZero && items.size < pageSizeLimit) {
            val rawUnreadIds = items.asSequence().filter { !it.read }.map { it.id }.toHashSet()
            val beforeSize = unconfirmedOverlaidIds.size
            unconfirmedOverlaidIds.retainAll { id -> id in rawUnreadIds || id in pendingMarkReadIds }
            // Any ID present in this complete (< pageSizeLimit) server list as read=true is already settled.
            val rawReadIds = items.asSequence().filter { it.read }.map { it.id }.toHashSet()
            unconfirmedOverlaidIds.removeAll(rawReadIds)
            if (unconfirmedOverlaidIds.size != beforeSize) {
                changed = true
            }
        }
        val mapped = items.map { item ->
            if (item.read) {
                if (fromAuthoritativeServerPayload) {
                    if (pendingMarkReadIds.remove(item.id)) changed = true
                    if (unconfirmedOverlaidIds.remove(item.id)) changed = true
                }
                item
            } else {
                val readLocally = item.id in locallyReadIds
                val readByTopicFloor = isAutoReadableByTopicFloor(item) &&
                    confirmedFloorForTopic(item.topicId) >= item.postNumber
                if (readLocally || readByTopicFloor) {
                    if (addBounded(locallyReadIds, item.id, MAX_TRACKED_IDS)) changed = true
                    if (readByTopicFloor) {
                        if (addBounded(pendingMarkReadIds, item.id, MAX_PENDING_IDS)) changed = true
                    }
                    if (fromAuthoritativeServerPayload) {
                        if (addBounded(unconfirmedOverlaidIds, item.id, MAX_PENDING_IDS)) changed = true
                    }
                    item.copy(read = true)
                } else {
                    item
                }
            }
        }
        if (changed) {
            persistNowLocked()
        }
        return mapped
    }

    /**
     * 对 `/session/current.json` 或 `MessageBus /notification/:id` 推送的服务端原始未读总数扣除本地已点开但尚未在服务端核销的条目数，
     * 既彻底阻止挑战期间服务端旧计数把底部红点重新点亮，又保证真正新到达的通知（`+1`）立即准确反映。
     */
    @Synchronized
    fun adjustExternalServerUnreadCount(serverReportedUnread: Int): Int {
        if (NativeLindoCoreBridge.loaded) {
            val valOut = NativeLindoCoreBridge.callSync(
                "notif_read_adjust_unread",
                buildJsonObject { put("serverReportedUnread", serverReportedUnread) }
            )?.let { runCatching { it.jsonPrimitive.intOrNull }.getOrNull() }
            if (valOut != null) {
                return valOut
            }
        }
        return (serverReportedUnread.coerceAtLeast(0) - unconfirmedOverlaidIds.size).coerceAtLeast(0)
    }

    @Synchronized
    fun snapshotPendingIds(): List<Int> {
        if (NativeLindoCoreBridge.loaded) {
            val arr = NativeLindoCoreBridge.callSync("notif_read_snapshot_pending")
                ?.let { runCatching { it.jsonArray }.getOrNull() }
            if (arr != null) {
                return arr.mapNotNull { it.jsonPrimitive.intOrNull }
            }
        }
        return pendingMarkReadIds.toList()
    }

    @Synchronized
    fun isLocallyRead(id: Int): Boolean {
        if (NativeLindoCoreBridge.loaded) {
            val flag = NativeLindoCoreBridge.callSync(
                "notif_read_is_locally_read",
                buildJsonObject { put("id", id) }
            )?.let { runCatching { it.jsonPrimitive.booleanOrNull }.getOrNull() }
            if (flag != null) {
                return flag
            }
        }
        return id > 0 && id in locallyReadIds
    }

    fun resolveAuthoritativeUnreadCount(
        pageZeroItems: List<UserNotificationItem>,
        previousCachedCount: Int,
        pageSizeLimit: Int = 60
    ): Int {
        if (NativeLindoCoreBridge.loaded) {
            val count = NativeLindoCoreBridge.callSync(
                "notif_read_resolve_unread",
                buildJsonObject {
                    put("readFlags", buildJsonArray { pageZeroItems.forEach { add(JsonPrimitive(it.read)) } })
                    put("previousCachedCount", previousCachedCount)
                    put("pageSizeLimit", pageSizeLimit)
                }
            )?.let { runCatching { it.jsonPrimitive.intOrNull }.getOrNull() }
            if (count != null) {
                return count
            }
        }
        val pageUnread = pageZeroItems.count { !it.read }
        return if (pageZeroItems.size < pageSizeLimit || pageUnread < pageZeroItems.size) {
            pageUnread
        } else {
            maxOf(previousCachedCount.coerceAtLeast(0), pageUnread)
        }
    }

    @Synchronized
    fun export(): String {
        if (NativeLindoCoreBridge.loaded) {
            val exported = NativeLindoCoreBridge.callSync("notif_read_export")
                ?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() }
            if (exported != null) {
                return exported
            }
        }
        if (ownerUsername.isEmpty() ||
            (locallyReadIds.isEmpty() && pendingMarkReadIds.isEmpty() && unconfirmedOverlaidIds.isEmpty())
        ) {
            return ""
        }
        fun encodeSet(set: LinkedHashSet<Int>, cap: Int): String =
            set.toList().takeLast(cap).joinToString(",")
        return listOf(
            FORMAT_VERSION,
            ownerUsername,
            encodeSet(locallyReadIds, PERSIST_TRACKED_CAP),
            encodeSet(pendingMarkReadIds, PERSIST_PENDING_CAP),
            encodeSet(unconfirmedOverlaidIds, PERSIST_PENDING_CAP)
        ).joinToString("|")
    }

    @Synchronized
    fun restore(encoded: String?) {
        if (NativeLindoCoreBridge.loaded) {
            val ok = NativeLindoCoreBridge.callSync(
                "notif_read_restore",
                buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
            )
            if (ok != null) {
                return
            }
        }
        locallyReadIds.clear()
        pendingMarkReadIds.clear()
        unconfirmedOverlaidIds.clear()
        ownerUsername = ""
        val raw = encoded?.trim().orEmpty()
        if (raw.isEmpty()) return
        val parts = raw.split('|')
        if (parts.size < 4 || parts[0] != FORMAT_VERSION) return
        val restoredOwner = cleanOwner(parts[1])
        if (restoredOwner.isEmpty()) return
        ownerUsername = restoredOwner
        fun decodeInto(segment: String, target: LinkedHashSet<Int>, cap: Int) {
            if (segment.isBlank()) return
            for (token in segment.split(',')) {
                val id = token.trim().toIntOrNull() ?: continue
                if (id > 0) {
                    addBounded(target, id, cap)
                }
            }
        }
        decodeInto(parts[2], locallyReadIds, MAX_TRACKED_IDS)
        decodeInto(parts[3], pendingMarkReadIds, MAX_PENDING_IDS)
        if (parts.size >= 5) {
            decodeInto(parts[4], unconfirmedOverlaidIds, MAX_PENDING_IDS)
        } else {
            pendingMarkReadIds.forEach { addBounded(unconfirmedOverlaidIds, it, MAX_PENDING_IDS) }
        }
        pendingMarkReadIds.forEach { addBounded(locallyReadIds, it, MAX_TRACKED_IDS) }
    }

    @Synchronized
    fun clear(persist: Boolean = false) {
        if (NativeLindoCoreBridge.loaded) {
            val ok = NativeLindoCoreBridge.callSync(
                "notif_read_clear",
                buildJsonObject { put("persist", persist) }
            )
            if (ok != null) {
                if (persist) {
                    runCatching { onPersist?.invoke("") }
                }
                return
            }
        }
        ownerUsername = ""
        locallyReadIds.clear()
        pendingMarkReadIds.clear()
        unconfirmedOverlaidIds.clear()
        if (persist) {
            runCatching { onPersist?.invoke("") }
        }
    }

    private fun persistNowLocked() {
        val hook = onPersist ?: return
        val payload = export()
        runCatching { hook(payload) }
    }

    private fun addBounded(set: LinkedHashSet<Int>, id: Int, maxEntries: Int): Boolean {
        if (set.contains(id)) return false
        set.add(id)
        while (set.size > maxEntries) {
            val iter = set.iterator()
            if (!iter.hasNext()) break
            iter.next()
            iter.remove()
        }
        return true
    }
}
