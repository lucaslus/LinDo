package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonArray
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
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * 社区聊天已读水位与待补写回执协调器：
 * - 维护当前登录会话的本地已读水位 (`locallyReadThrough`)、服务端确认水位 (`serverConfirmedThrough`)
 *   与待回写队列 (`pendingMarkReads`)，支持跨进程持久化，避免切后台、重启或 Cloudflare 拦截
 *   `PUT /chat/api/channels/:id/read` / `GET /session/csrf.json` 时会话红点卡死或反复回弹；
 * - 用户在会话内看到最新消息后立即推进 `locallyReadThrough` 消除红点，同时保留 `pendingMarkReads`
 *   直至服务端 `2xx` 确认或后续 `/chat/api/me/channels` 快照证实 `memberRead` 已追平，并在过盾或网络恢复后自动静默补写。
 */
object ChatReadCoordinator {
    private const val FORMAT_VERSION = "v1"
    private const val MAX_TRACKED_CHANNELS = 160
    private const val MAX_PENDING_CHANNELS = 80
    private const val PERSIST_CHANNELS_CAP = 120

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private var ownerUsername: String = ""
    private val locallyReadThrough = LinkedHashMap<Int, Long>()
    private val serverConfirmedThrough = LinkedHashMap<Int, Long>()
    private val pendingMarkReads = LinkedHashMap<Int, Long>()

    private fun cleanOwner(username: String?): String =
        username?.trim()?.lowercase()?.takeIf { it.isNotEmpty() && it != "linuxdo_user" }.orEmpty()

    private fun persistFromNative(obj: JsonObject?) {
        if (obj == null) return
        if (obj["changed"]?.jsonPrimitive?.booleanOrNull == true) {
            val exported = obj["exported"]?.jsonPrimitive?.contentOrNull.orEmpty()
            runCatching { onPersist?.invoke(exported) }
        }
    }

    private fun decodePairsArray(arr: JsonArray?): List<Pair<Int, Long>> {
        if (arr == null) return emptyList()
        return arr.mapNotNull { el ->
            val pair = runCatching { el.jsonArray }.getOrNull() ?: return@mapNotNull null
            if (pair.size < 2) return@mapNotNull null
            val chId = pair[0].jsonPrimitive.intOrNull ?: return@mapNotNull null
            val msgId = pair[1].jsonPrimitive.longOrNull ?: return@mapNotNull null
            chId to msgId
        }
    }

    @Synchronized
    fun ensureOwner(username: String?) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "chat_read_ensure_owner",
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
            locallyReadThrough.clear()
            serverConfirmedThrough.clear()
            pendingMarkReads.clear()
            ownerUsername = clean
            persistNowLocked()
            return
        }
        ownerUsername = clean
    }

    @Synchronized
    fun acknowledgeLocalRead(username: String?, channelId: Int, throughMessageId: Long): Boolean {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "chat_read_ack_local",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                    put("channelId", channelId)
                    put("throughMessageId", throughMessageId)
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return res["ackChanged"]?.jsonPrimitive?.booleanOrNull ?: false
            }
        }
        if (channelId <= 0 || throughMessageId <= 0L) return false
        ensureOwner(username)
        var changed = false
        val prevLocal = locallyReadThrough[channelId] ?: 0L
        if (throughMessageId > prevLocal) {
            putBounded(locallyReadThrough, channelId, throughMessageId, MAX_TRACKED_CHANNELS)
            changed = true
        }
        val confirmed = serverConfirmedThrough[channelId] ?: 0L
        if (throughMessageId > confirmed) {
            val prevPending = pendingMarkReads[channelId] ?: 0L
            if (throughMessageId > prevPending) {
                putBounded(pendingMarkReads, channelId, throughMessageId, MAX_PENDING_CHANNELS)
                changed = true
            }
        }
        if (changed) {
            persistNowLocked()
        }
        return changed
    }

    @Synchronized
    fun onServerMarkReadConfirmed(username: String?, channelId: Int, throughMessageId: Long) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "chat_read_confirm_server",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                    put("channelId", channelId)
                    put("throughMessageId", throughMessageId)
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        if (channelId <= 0 || throughMessageId <= 0L) return
        ensureOwner(username)
        var changed = false
        val prevLocal = locallyReadThrough[channelId] ?: 0L
        if (throughMessageId > prevLocal) {
            putBounded(locallyReadThrough, channelId, throughMessageId, MAX_TRACKED_CHANNELS)
            changed = true
        }
        val prevConfirmed = serverConfirmedThrough[channelId] ?: 0L
        if (throughMessageId > prevConfirmed) {
            putBounded(serverConfirmedThrough, channelId, throughMessageId, MAX_TRACKED_CHANNELS)
            changed = true
        }
        val pending = pendingMarkReads[channelId]
        if (pending != null && pending <= throughMessageId) {
            pendingMarkReads.remove(channelId)
            changed = true
        }
        if (changed) {
            persistNowLocked()
        }
    }

    @Synchronized
    fun discardPendingChannel(username: String?, channelId: Int) {
        if (NativeLindoCoreBridge.loaded) {
            val res = NativeLindoCoreBridge.callSync(
                "chat_read_discard_pending",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                    put("channelId", channelId)
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        if (channelId <= 0) return
        val clean = cleanOwner(username)
        if (clean.isNotEmpty() && ownerUsername.isNotEmpty() && ownerUsername != clean) return
        if (pendingMarkReads.remove(channelId) != null) {
            persistNowLocked()
        }
    }

    @Synchronized
    internal fun reconcileChannelSnapshot(username: String?, channels: List<ChatChannel>) {
        if (NativeLindoCoreBridge.loaded) {
            if (channels.isEmpty()) return
            val res = NativeLindoCoreBridge.callSync(
                "chat_read_reconcile_channels",
                buildJsonObject {
                    put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                    put(
                        "channels",
                        buildJsonArray {
                            for (ch in channels) {
                                add(
                                    buildJsonObject {
                                        put("id", ch.id)
                                        put("unread", ch.unread)
                                        put("threadUnread", ch.threadUnread)
                                        put("lastId", ch.lastId?.let(::JsonPrimitive) ?: JsonNull)
                                        put("memberRead", ch.memberRead?.let(::JsonPrimitive) ?: JsonNull)
                                    }
                                )
                            }
                        }
                    )
                }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (res != null) {
                persistFromNative(res)
                return
            }
        }
        if (channels.isEmpty()) return
        ensureOwner(username)
        var changed = false
        for (ch in channels) {
            if (ch.id <= 0) continue
            val serverRead = ch.memberRead ?: 0L
            if (serverRead > 0L) {
                if (serverRead > (serverConfirmedThrough[ch.id] ?: 0L)) {
                    putBounded(serverConfirmedThrough, ch.id, serverRead, MAX_TRACKED_CHANNELS)
                    changed = true
                }
                if (serverRead > (locallyReadThrough[ch.id] ?: 0L)) {
                    putBounded(locallyReadThrough, ch.id, serverRead, MAX_TRACKED_CHANNELS)
                    changed = true
                }
            }
            val pending = pendingMarkReads[ch.id]
            if (pending != null) {
                val mainClearedOnServer = ch.unread <= ch.threadUnread &&
                    (ch.lastId == null || ch.lastId >= pending)
                if (serverRead >= pending || mainClearedOnServer) {
                    val effectiveConfirmed = maxOf(serverRead, pending)
                    if (effectiveConfirmed > (serverConfirmedThrough[ch.id] ?: 0L)) {
                        putBounded(serverConfirmedThrough, ch.id, effectiveConfirmed, MAX_TRACKED_CHANNELS)
                    }
                    pendingMarkReads.remove(ch.id)
                    changed = true
                }
            }
        }
        if (changed) {
            persistNowLocked()
        }
    }

    @Synchronized
    fun snapshotLocalReadThrough(username: String?): Map<Int, Long> {
        if (NativeLindoCoreBridge.loaded) {
            val snap = NativeLindoCoreBridge.callSync(
                "chat_read_snapshot",
                buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (snap != null) {
                return LinkedHashMap<Int, Long>().apply {
                    for ((k, v) in decodePairsArray(snap["localReadThrough"]?.jsonArray)) {
                        put(k, v)
                    }
                }
            }
        }
        val clean = cleanOwner(username)
        if (clean.isEmpty() || (ownerUsername.isNotEmpty() && ownerUsername != clean)) return emptyMap()
        return LinkedHashMap(locallyReadThrough)
    }

    @Synchronized
    fun snapshotServerConfirmedThrough(username: String?): Map<Int, Long> {
        if (NativeLindoCoreBridge.loaded) {
            val snap = NativeLindoCoreBridge.callSync(
                "chat_read_snapshot",
                buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (snap != null) {
                return LinkedHashMap<Int, Long>().apply {
                    for ((k, v) in decodePairsArray(snap["serverConfirmedThrough"]?.jsonArray)) {
                        put(k, v)
                    }
                }
            }
        }
        val clean = cleanOwner(username)
        if (clean.isEmpty() || (ownerUsername.isNotEmpty() && ownerUsername != clean)) return emptyMap()
        return LinkedHashMap(serverConfirmedThrough)
    }

    @Synchronized
    fun snapshotPendingReads(username: String?): List<Pair<Int, Long>> {
        if (NativeLindoCoreBridge.loaded) {
            val snap = NativeLindoCoreBridge.callSync(
                "chat_read_snapshot",
                buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
            )?.let { runCatching { it.jsonObject }.getOrNull() }
            if (snap != null) {
                return decodePairsArray(snap["pendingReads"]?.jsonArray)
            }
        }
        val clean = cleanOwner(username)
        if (clean.isEmpty() || (ownerUsername.isNotEmpty() && ownerUsername != clean)) return emptyList()
        return pendingMarkReads.entries.map { it.key to it.value }
    }

    @Synchronized
    fun export(): String {
        if (NativeLindoCoreBridge.loaded) {
            val exported = NativeLindoCoreBridge.callSync("chat_read_export")
                ?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() }
            if (exported != null) {
                return exported
            }
        }
        if (ownerUsername.isEmpty() ||
            (locallyReadThrough.isEmpty() && serverConfirmedThrough.isEmpty() && pendingMarkReads.isEmpty())
        ) {
            return ""
        }
        fun encodeMap(map: LinkedHashMap<Int, Long>, cap: Int): String =
            map.entries.toList().takeLast(cap).joinToString(",") { "${it.key}:${it.value}" }
        return listOf(
            FORMAT_VERSION,
            ownerUsername,
            encodeMap(locallyReadThrough, PERSIST_CHANNELS_CAP),
            encodeMap(serverConfirmedThrough, PERSIST_CHANNELS_CAP),
            encodeMap(pendingMarkReads, MAX_PENDING_CHANNELS)
        ).joinToString("|")
    }

    @Synchronized
    fun restore(encoded: String?) {
        if (NativeLindoCoreBridge.loaded) {
            val ok = NativeLindoCoreBridge.callSync(
                "chat_read_restore",
                buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
            )
            if (ok != null) {
                return
            }
        }
        locallyReadThrough.clear()
        serverConfirmedThrough.clear()
        pendingMarkReads.clear()
        ownerUsername = ""
        val raw = encoded?.trim().orEmpty()
        if (raw.isEmpty()) return
        val parts = raw.split('|')
        if (parts.size < 5 || parts[0] != FORMAT_VERSION) return
        val restoredOwner = cleanOwner(parts[1])
        if (restoredOwner.isEmpty()) return
        ownerUsername = restoredOwner
        fun decodeInto(segment: String, target: LinkedHashMap<Int, Long>, cap: Int) {
            if (segment.isBlank()) return
            for (token in segment.split(',')) {
                val sep = token.indexOf(':')
                if (sep <= 0) continue
                val chId = token.substring(0, sep).trim().toIntOrNull() ?: continue
                val msgId = token.substring(sep + 1).trim().toLongOrNull() ?: continue
                if (chId > 0 && msgId > 0L) {
                    putBounded(target, chId, maxOf(target[chId] ?: 0L, msgId), cap)
                }
            }
        }
        decodeInto(parts[2], locallyReadThrough, MAX_TRACKED_CHANNELS)
        decodeInto(parts[3], serverConfirmedThrough, MAX_TRACKED_CHANNELS)
        decodeInto(parts[4], pendingMarkReads, MAX_PENDING_CHANNELS)
        for ((chId, confirmedId) in serverConfirmedThrough) {
            if (confirmedId > (locallyReadThrough[chId] ?: 0L)) {
                putBounded(locallyReadThrough, chId, confirmedId, MAX_TRACKED_CHANNELS)
            }
            val pending = pendingMarkReads[chId]
            if (pending != null && pending <= confirmedId) {
                pendingMarkReads.remove(chId)
            }
        }
    }

    @Synchronized
    fun clear(persist: Boolean = false) {
        if (NativeLindoCoreBridge.loaded) {
            val ok = NativeLindoCoreBridge.callSync(
                "chat_read_clear",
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
        locallyReadThrough.clear()
        serverConfirmedThrough.clear()
        pendingMarkReads.clear()
        if (persist) {
            runCatching { onPersist?.invoke("") }
        }
    }

    private fun persistNowLocked() {
        val hook = onPersist ?: return
        val payload = export()
        runCatching { hook(payload) }
    }

    private fun putBounded(map: LinkedHashMap<Int, Long>, key: Int, value: Long, maxEntries: Int) {
        map.remove(key)
        map[key] = value
        while (map.size > maxEntries) {
            val iter = map.entries.iterator()
            if (!iter.hasNext()) break
            iter.next()
            iter.remove()
        }
    }
}
