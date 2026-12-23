package do_.linux.lindo.core.site

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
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

    var entries by mutableStateOf<List<PinnedTopicEntry>>(emptyList())
        private set

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private fun decodeEntries(arr: JsonArray?): List<PinnedTopicEntry> {
        if (arr == null) return emptyList()
        return arr.mapNotNull { el ->
            val obj = runCatching { el.jsonObject }.getOrNull() ?: return@mapNotNull null
            val tid = obj["topicId"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
            val tags = obj["tags"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
            PinnedTopicEntry(
                topicId = tid,
                title = obj["title"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                categoryName = obj["categoryName"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                pinnedAtMs = obj["pinnedAtMs"]?.jsonPrimitive?.longOrNull ?: 0L,
                categoryColorHex = obj["categoryColorHex"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                categoryRestricted = obj["categoryRestricted"]?.jsonPrimitive?.booleanOrNull ?: false,
                tags = tags,
                authorUsername = obj["authorUsername"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                authorAvatarTemplate = obj["authorAvatarTemplate"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                opVerified = obj["opVerified"]?.jsonPrimitive?.booleanOrNull ?: false
            )
        }
    }

    private fun persistSafe(encoded: String) {
        runCatching { onPersist?.invoke(encoded) }
    }

    fun parseTopicIdFromInput(raw: String): Int? {
        if (!NativeLindoCoreBridge.loaded) return null
        return NativeLindoCoreBridge.callSyncNullableInt(
            "ug_pinned_parse_topic_id",
            buildJsonObject { put("raw", raw) }
        )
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
        return synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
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
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
            persistSafe(res["encoded"]?.jsonPrimitive?.contentOrNull.orEmpty())
            res["nowPinned"]?.jsonPrimitive?.booleanOrNull ?: false
        }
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
        return synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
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
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
            val encoded = res["encoded"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull ?: return@synchronized false
            persistSafe(encoded)
            true
        }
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
        return synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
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
            val updated = res["updated"]?.jsonPrimitive?.booleanOrNull ?: false
            if (!updated) return@synchronized false
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
            persistSafe(res["encoded"]?.jsonPrimitive?.contentOrNull.orEmpty())
            true
        }
    }

    fun unpin(topicId: Int): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        return synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
                "ug_pinned_unpin",
                buildJsonObject { put("topicId", topicId) }
            )
            val removed = res["removed"]?.jsonPrimitive?.booleanOrNull ?: false
            if (!removed) return@synchronized false
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
            persistSafe(res["encoded"]?.jsonPrimitive?.contentOrNull.orEmpty())
            true
        }
    }

    fun move(topicId: Int, moveUp: Boolean): Boolean {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return false
        return synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
                "ug_pinned_move",
                buildJsonObject {
                    put("topicId", topicId)
                    put("moveUp", moveUp)
                }
            )
            val moved = res["moved"]?.jsonPrimitive?.booleanOrNull ?: false
            if (!moved) return@synchronized false
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
            persistSafe(res["encoded"]?.jsonPrimitive?.contentOrNull.orEmpty())
            true
        }
    }

    fun export(): String = synchronized(lock) {
        if (!NativeLindoCoreBridge.loaded) return@synchronized ""
        NativeLindoCoreBridge.callSyncString("ug_pinned_export")
    }

    fun restore(encoded: String?) {
        if (!NativeLindoCoreBridge.loaded) return
        synchronized(lock) {
            val res = NativeLindoCoreBridge.callSyncObject(
                "ug_pinned_restore",
                buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
            )
            val nextEntries = decodeEntries(res["entries"]?.jsonArray)
            runUiSafeStateWrite { entries = nextEntries }
        }
    }

    fun clear(persist: Boolean = true) {
        synchronized(lock) {
            if (!NativeLindoCoreBridge.loaded) {
                runUiSafeStateWrite { entries = emptyList() }
                if (persist) persistSafe("")
                return
            }
            val res = NativeLindoCoreBridge.callSyncObject(
                "ug_pinned_clear",
                buildJsonObject { put("persist", persist) }
            )
            runUiSafeStateWrite { entries = emptyList() }
            if (res["shouldPersist"]?.jsonPrimitive?.booleanOrNull == true) {
                persistSafe("")
            }
        }
    }

    fun resetForTest() {
        synchronized(lock) {
            onPersist = null
            clear(persist = false)
        }
    }
}
