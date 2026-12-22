package do_.linux.lindo.core.site

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

data class TopicOpenFloorPlan(
    val targetFloor: Int?,
    val resumedFromHistory: Boolean
)

data class VisibleFloorSlice(
    val floor: Int,
    val offsetPx: Int,
    val sizePx: Int
)

/**
 * Thin Kotlin facade over `crates/lindo-core`'s canonical `TopicLastViewedFloorStoreState`.
 */
object TopicLastViewedFloorStore {
    internal const val MAX_ENTRIES = 500

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    @Synchronized
    fun record(topicId: Int, floor: Int): Boolean =
        NativeLindoCoreBridge.callSyncBool(
            "ug_floor_record",
            buildJsonObject {
                put("topicId", topicId)
                put("floor", floor)
                put("touchOnSame", true)
            }
        )

    fun get(topicId: Int): Int? =
        NativeLindoCoreBridge.callSyncNullableInt(
            "ug_floor_get",
            buildJsonObject { put("topicId", topicId) }
        )

    @Synchronized
    fun remove(topicId: Int, persistNow: Boolean = false) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_floor_remove",
            buildJsonObject {
                put("topicId", topicId)
                put("persistNow", persistNow)
            }
        )
        val persisted = res["persisted"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
        if (persisted != null) {
            onPersist?.invoke(persisted)
        }
    }

    @Synchronized
    fun clear(persist: Boolean = true) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_floor_clear",
            buildJsonObject { put("persist", persist) }
        )
        val persisted = res["persisted"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
        if (persisted != null) {
            onPersist?.invoke(persisted)
        }
    }

    fun export(): String = NativeLindoCoreBridge.callSyncString("ug_floor_export")

    @Synchronized
    fun restore(encoded: String?) {
        NativeLindoCoreBridge.callSync(
            "ug_floor_restore",
            buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
        )
    }

    @Synchronized
    fun flushPendingPersist() {
        val res = NativeLindoCoreBridge.callSyncObject("ug_floor_flush_persist")
        val persisted = res["persisted"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
        if (persisted != null) {
            onPersist?.invoke(persisted)
        }
    }

    @Synchronized
    internal fun resetForTest() {
        NativeLindoCoreBridge.callSync(
            "ug_floor_clear",
            buildJsonObject { put("persist", false) }
        )
        onPersist = null
    }
}

internal fun resolveTopicOpenFloor(
    explicitTargetFloor: Int?,
    isManualRetry: Boolean,
    bypassCache: Boolean,
    openTabFloor: Int?,
    rememberReadingFloor: Boolean,
    localLastViewedFloor: Int?,
    serverLastReadFloor: Int?,
    topicHighestPostNumber: Int
): TopicOpenFloorPlan {
    val res = NativeLindoCoreBridge.callSyncObject(
        "ug_floor_resolve_open",
        buildJsonObject {
            put("explicitTargetFloor", explicitTargetFloor?.let(::JsonPrimitive) ?: JsonNull)
            put("isManualRetry", isManualRetry)
            put("bypassCache", bypassCache)
            put("openTabFloor", openTabFloor?.let(::JsonPrimitive) ?: JsonNull)
            put("rememberReadingFloor", rememberReadingFloor)
            put("localLastViewedFloor", localLastViewedFloor?.let(::JsonPrimitive) ?: JsonNull)
            put("serverLastReadFloor", serverLastReadFloor?.let(::JsonPrimitive) ?: JsonNull)
            put("topicHighestPostNumber", topicHighestPostNumber)
        }
    )
    return TopicOpenFloorPlan(
        targetFloor = res["targetFloor"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.intOrNull,
        resumedFromHistory = res["resumedFromHistory"]?.jsonPrimitive?.booleanOrNull ?: false
    )
}

internal fun resolveAnchorVisibleFloor(
    firstVisibleItemIndex: Int,
    firstVisibleItemScrollOffset: Int,
    firstLoadedFloor: Int?,
    visiblePostSlices: List<VisibleFloorSlice>,
    viewportStartOffset: Int = 0
): Int? = NativeLindoCoreBridge.callSyncNullableInt(
    "ug_floor_resolve_anchor",
    buildJsonObject {
        put("firstVisibleItemIndex", firstVisibleItemIndex)
        put("firstVisibleItemScrollOffset", firstVisibleItemScrollOffset)
        put("firstLoadedFloor", firstLoadedFloor?.let(::JsonPrimitive) ?: JsonNull)
        put(
            "visiblePostSlices",
            buildJsonArray {
                for (slice in visiblePostSlices) {
                    add(
                        buildJsonObject {
                            put("floor", slice.floor)
                            put("offsetPx", slice.offsetPx)
                            put("sizePx", slice.sizePx)
                        }
                    )
                }
            }
        )
        put("viewportStartOffset", viewportStartOffset)
    }
)
