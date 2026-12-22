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
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * Thin thread-safe Kotlin facade over `crates/lindo-core`'s canonical `ChatReadCoordinatorState`.
 */
object ChatReadCoordinator {
    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private fun persistFromNative(obj: JsonObject) {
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
        val res = NativeLindoCoreBridge.callSyncObject(
            "chat_read_ensure_owner",
            buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
        )
        persistFromNative(res)
    }

    @Synchronized
    fun acknowledgeLocalRead(username: String?, channelId: Int, throughMessageId: Long): Boolean {
        if (channelId <= 0 || throughMessageId <= 0L) return false
        val res = NativeLindoCoreBridge.callSyncObject(
            "chat_read_ack_local",
            buildJsonObject {
                put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                put("channelId", channelId)
                put("throughMessageId", throughMessageId)
            }
        )
        persistFromNative(res)
        return res["ackChanged"]?.jsonPrimitive?.booleanOrNull ?: false
    }

    @Synchronized
    fun onServerMarkReadConfirmed(username: String?, channelId: Int, throughMessageId: Long) {
        if (channelId <= 0 || throughMessageId <= 0L) return
        val res = NativeLindoCoreBridge.callSyncObject(
            "chat_read_confirm_server",
            buildJsonObject {
                put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                put("channelId", channelId)
                put("throughMessageId", throughMessageId)
            }
        )
        persistFromNative(res)
    }

    @Synchronized
    fun discardPendingChannel(username: String?, channelId: Int) {
        if (channelId <= 0) return
        val res = NativeLindoCoreBridge.callSyncObject(
            "chat_read_discard_pending",
            buildJsonObject {
                put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                put("channelId", channelId)
            }
        )
        persistFromNative(res)
    }

    @Synchronized
    internal fun reconcileChannelSnapshot(username: String?, channels: List<ChatChannel>) {
        if (channels.isEmpty()) return
        val res = NativeLindoCoreBridge.callSyncObject(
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
        )
        persistFromNative(res)
    }

    @Synchronized
    fun snapshotLocalReadThrough(username: String?): Map<Int, Long> {
        val snap = NativeLindoCoreBridge.callSyncObject(
            "chat_read_snapshot",
            buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
        )
        return LinkedHashMap<Int, Long>().apply {
            for ((k, v) in decodePairsArray(snap["localReadThrough"]?.jsonArray)) {
                put(k, v)
            }
        }
    }

    @Synchronized
    fun snapshotServerConfirmedThrough(username: String?): Map<Int, Long> {
        val snap = NativeLindoCoreBridge.callSyncObject(
            "chat_read_snapshot",
            buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
        )
        return LinkedHashMap<Int, Long>().apply {
            for ((k, v) in decodePairsArray(snap["serverConfirmedThrough"]?.jsonArray)) {
                put(k, v)
            }
        }
    }

    @Synchronized
    fun snapshotPendingReads(username: String?): List<Pair<Int, Long>> {
        val snap = NativeLindoCoreBridge.callSyncObject(
            "chat_read_snapshot",
            buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
        )
        return decodePairsArray(snap["pendingReads"]?.jsonArray)
    }

    @Synchronized
    fun export(): String = NativeLindoCoreBridge.callSyncString("chat_read_export")

    @Synchronized
    fun restore(encoded: String?) {
        NativeLindoCoreBridge.requireCallSync(
            "chat_read_restore",
            buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
        )
    }

    @Synchronized
    fun clear(persist: Boolean = false) {
        NativeLindoCoreBridge.requireCallSync(
            "chat_read_clear",
            buildJsonObject { put("persist", persist) }
        )
        if (persist) {
            runCatching { onPersist?.invoke("") }
        }
    }
}
