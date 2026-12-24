package do_.linux.lindo.core.site

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.MonotonicPersistGate
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.serialization.Serializable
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

@Serializable
data class PinnedTopicEntry(
    val topicId: Int,
    val title: String,
    val categoryName: String = "",
    val pinnedAtMs: Long = 0L,
    val categoryColorHex: String = "",
    val categoryRestricted: Boolean = false,
    val tags: List<String> = emptyList(),
    val authorUsername: String = "",
    val authorAvatarTemplate: String = "",
    val opVerified: Boolean = false
)

/**
 * Thin Compose-reactive facade over `crates/lindo-core`'s canonical `PinnedTopicsStoreState`.
 */
object PinnedTopicsStore {
    internal const val MAX_ITEMS = 20
    private val lock = Any()
    private val persistGate = MonotonicPersistGate()

    var entries by mutableStateOf<List<PinnedTopicEntry>>(emptyList())
        private set

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private fun decodeEntries(arr: JsonArray?): List<PinnedTopicEntry> {
        if (arr == null) return emptyList()
        return arr.mapNotNull { el ->
            val obj = el as? JsonObject ?: return@mapNotNull null
            val tid = (obj["topicId"] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
            val tags = (obj["tags"] as? JsonArray)
                ?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
                .orEmpty()
            PinnedTopicEntry(
                topicId = tid,
                title = (obj["title"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                categoryName = (obj["categoryName"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                pinnedAtMs = (obj["pinnedAtMs"] as? JsonPrimitive)?.longOrNull ?: 0L,
                categoryColorHex = (obj["categoryColorHex"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                categoryRestricted = (obj["categoryRestricted"] as? JsonPrimitive)?.booleanOrNull ?: false,
                tags = tags,
                authorUsername = (obj["authorUsername"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                authorAvatarTemplate = (obj["authorAvatarTemplate"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                opVerified = (obj["opVerified"] as? JsonPrimitive)?.booleanOrNull ?: false
            )
        }
    }

    private fun persistSafe(epoch: Long, encoded: String) {
        persistGate.persistIfLatest(epoch, encoded, onPersist)
    }

    fun parseTopicIdFromInput(raw: String): Int? {
        if (!NativeLindoCoreBridge.loaded) return null
        return runCatching {
            NativeLindoCoreBridge.callSyncNullableInt(
                "ug_pinned_parse_topic_id",
                buildJsonObject { put("raw", raw) }
            )
        }.getOrNull()
    }

    fun isPinned(topicId: Int): Boolean {
        if (topicId <= 0) return false
        // Read Compose snapshot state directly (kept in lockstep with Rust under `lock`); 0 JNI calls per recomposition.
        return entries.any { it.topicId == topicId }
    }

    fun toggle(
        topicId: Int,
        title: String,
        categoryName: String = "",
        nowMs: Long = System.currentTimeMillis(),
        categoryColorHex: String = "",
        categoryRestricted: Boolean = false,
        tags: List<String> = emptyList(),
        authorUsername: String = "",
        authorAvatarTemplate: String = "",
        opVerified: Boolean = false
    ): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        var encodedToPersist: String? = null
        var myEpoch = 0L
        val nowPinned = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_toggle",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("title", title)
                        put("categoryName", categoryName)
                        put("nowMs", nowMs)
                        put("categoryColorHex", categoryColorHex)
                        put("categoryRestricted", categoryRestricted)
                        put("tags", buildJsonArray { tags.forEach { add(JsonPrimitive(it)) } })
                        put("authorUsername", authorUsername)
                        put("authorAvatarTemplate", authorAvatarTemplate)
                        put("opVerified", opVerified)
                    }
                )
            }.getOrNull() ?: return@synchronized false
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized false
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            myEpoch = persistGate.bump()
            encodedToPersist = (res["encoded"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            (res["nowPinned"] as? JsonPrimitive)?.booleanOrNull ?: false
        }
        encodedToPersist?.let { persistSafe(myEpoch, it) }
        return nowPinned
    }

    fun pin(
        topicId: Int,
        title: String,
        categoryName: String = "",
        nowMs: Long = System.currentTimeMillis(),
        categoryColorHex: String = "",
        categoryRestricted: Boolean = false,
        tags: List<String> = emptyList(),
        authorUsername: String = "",
        authorAvatarTemplate: String = "",
        opVerified: Boolean = false
    ): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        var encodedToPersist: String? = null
        var myEpoch = 0L
        val pinned = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_pin",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("title", title)
                        put("categoryName", categoryName)
                        put("nowMs", nowMs)
                        put("categoryColorHex", categoryColorHex)
                        put("categoryRestricted", categoryRestricted)
                        put("tags", buildJsonArray { tags.forEach { add(JsonPrimitive(it)) } })
                        put("authorUsername", authorUsername)
                        put("authorAvatarTemplate", authorAvatarTemplate)
                        put("opVerified", opVerified)
                    }
                )
            }.getOrNull() ?: return@synchronized false
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized false
            val encoded = res["encoded"]?.takeUnless { it is JsonNull }?.let { it as? JsonPrimitive }?.contentOrNull
                ?: return@synchronized false
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            myEpoch = persistGate.bump()
            encodedToPersist = encoded
            true
        }
        encodedToPersist?.let { persistSafe(myEpoch, it) }
        return pinned
    }

    fun updateMetadataIfPinned(
        topicId: Int,
        title: String,
        categoryName: String = "",
        categoryColorHex: String = "",
        categoryRestricted: Boolean = false,
        tags: List<String> = emptyList(),
        authorUsername: String = "",
        authorAvatarTemplate: String = "",
        opVerified: Boolean = false
    ): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        var encodedToPersist: String? = null
        var myEpoch = 0L
        val updated = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_update_meta",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("title", title)
                        put("categoryName", categoryName)
                        put("categoryColorHex", categoryColorHex)
                        put("categoryRestricted", categoryRestricted)
                        put("tags", buildJsonArray { tags.forEach { add(JsonPrimitive(it)) } })
                        put("authorUsername", authorUsername)
                        put("authorAvatarTemplate", authorAvatarTemplate)
                        put("opVerified", opVerified)
                    }
                )
            }.getOrNull() ?: return@synchronized false
            val didUpdate = (res["updated"] as? JsonPrimitive)?.booleanOrNull ?: false
            if (!didUpdate) return@synchronized false
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized false
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            myEpoch = persistGate.bump()
            encodedToPersist = (res["encoded"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            true
        }
        encodedToPersist?.let { persistSafe(myEpoch, it) }
        return updated
    }

    fun unpin(topicId: Int): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        var encodedToPersist: String? = null
        var myEpoch = 0L
        val removed = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_unpin",
                    buildJsonObject { put("topicId", topicId) }
                )
            }.getOrNull() ?: return@synchronized false
            val didRemove = (res["removed"] as? JsonPrimitive)?.booleanOrNull ?: false
            if (!didRemove) return@synchronized false
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized false
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            myEpoch = persistGate.bump()
            encodedToPersist = (res["encoded"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            true
        }
        encodedToPersist?.let { persistSafe(myEpoch, it) }
        return removed
    }

    fun move(topicId: Int, moveUp: Boolean): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        var encodedToPersist: String? = null
        var myEpoch = 0L
        val moved = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_move",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("moveUp", moveUp)
                    }
                )
            }.getOrNull() ?: return@synchronized false
            val didMove = (res["moved"] as? JsonPrimitive)?.booleanOrNull ?: false
            if (!didMove) return@synchronized false
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized false
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            myEpoch = persistGate.bump()
            encodedToPersist = (res["encoded"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            true
        }
        encodedToPersist?.let { persistSafe(myEpoch, it) }
        return moved
    }

    fun export(): String = synchronized(lock) {
        if (!NativeLindoCoreBridge.loaded) return@synchronized ""
        runCatching { NativeLindoCoreBridge.callSyncString("ug_pinned_export") }.getOrDefault("")
    }

    fun restore(encoded: String?, persistNow: Boolean = false) {
        var myEpoch = 0L
        var toPersist: String? = null
        synchronized(lock) {
            myEpoch = persistGate.bump()
            if (!NativeLindoCoreBridge.loaded) {
                if (persistNow) toPersist = encoded.orEmpty()
                return@synchronized
            }
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_restore",
                    buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
                )
            }.getOrNull() ?: run {
                if (persistNow) toPersist = encoded.orEmpty()
                return@synchronized
            }
            val entriesArr = res["entries"] as? JsonArray ?: return@synchronized
            val nextEntries = decodeEntries(entriesArr)
            runUiSafeStateWrite { entries = nextEntries }
            if (persistNow) {
                toPersist = encoded.orEmpty()
            }
        }
        toPersist?.let { persistSafe(myEpoch, it) }
    }

    fun clear(persist: Boolean = true) {
        var shouldPersist = false
        var myEpoch = 0L
        synchronized(lock) {
            myEpoch = persistGate.bump()
            if (!NativeLindoCoreBridge.loaded) {
                runUiSafeStateWrite { entries = emptyList() }
                shouldPersist = persist
                return@synchronized
            }
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_pinned_clear",
                    buildJsonObject { put("persist", persist) }
                )
            }.getOrNull()
            runUiSafeStateWrite { entries = emptyList() }
            shouldPersist = (res?.get("shouldPersist") as? JsonPrimitive)?.booleanOrNull ?: persist
        }
        if (shouldPersist) {
            persistSafe(myEpoch, "")
        }
    }

    fun resetForTest() {
        synchronized(lock) {
            onPersist = null
        }
        clear(persist = false)
    }
}
