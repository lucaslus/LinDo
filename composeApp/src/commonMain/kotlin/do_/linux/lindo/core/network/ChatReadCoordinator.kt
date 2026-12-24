package do_.linux.lindo.core.network

import do_.linux.lindo.core.MonotonicPersistGate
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
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * Thin thread-safe Kotlin facade over `crates/lindo-core`'s canonical `ChatReadCoordinatorState`.
 */
object ChatReadCoordinator {
    private val lock = Any()
    private val persistGate = MonotonicPersistGate()

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private fun extractPersistIfChanged(obj: JsonObject): String? {
        if ((obj["changed"] as? JsonPrimitive)?.booleanOrNull == true) {
            return (obj["exported"] as? JsonPrimitive)?.contentOrNull.orEmpty()
        }
        return null
    }

    private fun persistSafe(epoch: Long, encoded: String) {
        persistGate.persistIfLatest(epoch, encoded, onPersist)
    }

    private fun decodePairsArray(arr: JsonArray?): List<Pair<Int, Long>> {
        if (arr == null) return emptyList()
        return arr.mapNotNull { el ->
            val pair = el as? JsonArray ?: return@mapNotNull null
            if (pair.size < 2) return@mapNotNull null
            val chId = (pair[0] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
            val msgId = (pair[1] as? JsonPrimitive)?.longOrNull ?: return@mapNotNull null
            chId to msgId
        }
    }

    fun ensureOwner(username: String?) {
        if (!NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val toPersist = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_ensure_owner",
                    buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
                )
            }.getOrNull() ?: return@synchronized null
            val exp = extractPersistIfChanged(res)
            if (exp != null) myEpoch = persistGate.bump()
            exp
        }
        toPersist?.let { persistSafe(myEpoch, it) }
    }

    fun acknowledgeLocalRead(username: String?, channelId: Int, throughMessageId: Long): Boolean {
        if (channelId <= 0 || throughMessageId <= 0L || !NativeLindoCoreBridge.loaded) return false
        var myEpoch = 0L
        var toPersist: String? = null
        val changed = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_ack_local",
                    buildJsonObject {
                        put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                        put("channelId", channelId)
                        put("throughMessageId", throughMessageId)
                    }
                )
            }.getOrNull() ?: return@synchronized false
            toPersist = extractPersistIfChanged(res)
            if (toPersist != null) myEpoch = persistGate.bump()
            (res["ackChanged"] as? JsonPrimitive)?.booleanOrNull ?: false
        }
        toPersist?.let { persistSafe(myEpoch, it) }
        return changed
    }

    fun onServerMarkReadConfirmed(username: String?, channelId: Int, throughMessageId: Long) {
        if (channelId <= 0 || throughMessageId <= 0L || !NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val toPersist = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_confirm_server",
                    buildJsonObject {
                        put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                        put("channelId", channelId)
                        put("throughMessageId", throughMessageId)
                    }
                )
            }.getOrNull() ?: return@synchronized null
            val exp = extractPersistIfChanged(res)
            if (exp != null) myEpoch = persistGate.bump()
            exp
        }
        toPersist?.let { persistSafe(myEpoch, it) }
    }

    fun discardPendingChannel(username: String?, channelId: Int) {
        if (channelId <= 0 || !NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val toPersist = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_discard_pending",
                    buildJsonObject {
                        put("username", username?.let(::JsonPrimitive) ?: JsonNull)
                        put("channelId", channelId)
                    }
                )
            }.getOrNull() ?: return@synchronized null
            val exp = extractPersistIfChanged(res)
            if (exp != null) myEpoch = persistGate.bump()
            exp
        }
        toPersist?.let { persistSafe(myEpoch, it) }
    }

    internal fun reconcileChannelSnapshot(username: String?, channels: List<ChatChannel>) {
        if (channels.isEmpty() || !NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val toPersist = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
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
            }.getOrNull() ?: return@synchronized null
            val exp = extractPersistIfChanged(res)
            if (exp != null) myEpoch = persistGate.bump()
            exp
        }
        toPersist?.let { persistSafe(myEpoch, it) }
    }

    fun snapshotLocalReadThrough(username: String?): Map<Int, Long> {
        if (!NativeLindoCoreBridge.loaded) return emptyMap()
        return synchronized(lock) {
            val snap = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_snapshot",
                    buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
                )
            }.getOrNull() ?: return@synchronized emptyMap()
            LinkedHashMap<Int, Long>().apply {
                for ((k, v) in decodePairsArray(snap["localReadThrough"] as? JsonArray)) {
                    put(k, v)
                }
            }
        }
    }

    fun snapshotServerConfirmedThrough(username: String?): Map<Int, Long> {
        if (!NativeLindoCoreBridge.loaded) return emptyMap()
        return synchronized(lock) {
            val snap = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_snapshot",
                    buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
                )
            }.getOrNull() ?: return@synchronized emptyMap()
            LinkedHashMap<Int, Long>().apply {
                for ((k, v) in decodePairsArray(snap["serverConfirmedThrough"] as? JsonArray)) {
                    put(k, v)
                }
            }
        }
    }

    fun snapshotPendingReads(username: String?): List<Pair<Int, Long>> {
        if (!NativeLindoCoreBridge.loaded) return emptyList()
        return synchronized(lock) {
            val snap = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "chat_read_snapshot",
                    buildJsonObject { put("username", username?.let(::JsonPrimitive) ?: JsonNull) }
                )
            }.getOrNull() ?: return@synchronized emptyList()
            decodePairsArray(snap["pendingReads"] as? JsonArray)
        }
    }

    fun export(): String = synchronized(lock) {
        if (!NativeLindoCoreBridge.loaded) return@synchronized ""
        runCatching { NativeLindoCoreBridge.callSyncString("chat_read_export") }.getOrDefault("")
    }

    fun restore(encoded: String?, persistNow: Boolean = false) {
        var myEpoch = 0L
        synchronized(lock) {
            myEpoch = persistGate.bump()
            if (NativeLindoCoreBridge.loaded) {
                runCatching {
                    NativeLindoCoreBridge.callSync(
                        "chat_read_restore",
                        buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
                    )
                }
            }
        }
        if (persistNow) {
            persistSafe(myEpoch, encoded.orEmpty())
        }
    }

    fun clear(persist: Boolean = false) {
        var myEpoch = 0L
        synchronized(lock) {
            myEpoch = persistGate.bump()
            if (NativeLindoCoreBridge.loaded) {
                runCatching {
                    NativeLindoCoreBridge.callSync(
                        "chat_read_clear",
                        buildJsonObject { put("persist", persist) }
                    )
                }
            }
        }
        if (persist) {
            persistSafe(myEpoch, "")
        }
    }
}
