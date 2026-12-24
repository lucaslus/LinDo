package do_.linux.lindo.core.site

import do_.linux.lindo.core.MonotonicPersistGate
import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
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
    private val lock = Any()
    private val persistGate = MonotonicPersistGate()

    @Volatile
    var onPersist: ((String) -> Unit)? = null

    private fun persistSafe(epoch: Long, encoded: String) {
        persistGate.persistIfLatest(epoch, encoded, onPersist)
    }

    fun record(topicId: Int, floor: Int): Boolean {
        if (topicId <= 0 || floor <= 0 || !NativeLindoCoreBridge.loaded) return false
        return synchronized(lock) {
            // Do NOT bump `persistGate` here: `record()` only marks dirty in memory until
            // `flushPendingPersist()` runs; bumping without persisting would cause a concurrent
            // `clear(persist = true)` / `restore(..., persistNow = true)` disk write to be dropped.
            runCatching {
                NativeLindoCoreBridge.callSyncBool(
                    "ug_floor_record",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("floor", floor)
                        // Match v1.1.76 LinkedHashMap(accessOrder = true): promote to MRU on same
                        // floor without dirtying disk state.
                        put("touchOnSame", true)
                    }
                )
            }.getOrDefault(false)
        }
    }

    fun get(topicId: Int): Int? {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return null
        return runCatching {
            NativeLindoCoreBridge.callSyncNullableInt(
                "ug_floor_get",
                buildJsonObject { put("topicId", topicId) }
            )
        }.getOrNull()
    }

    fun remove(topicId: Int, persistNow: Boolean = false) {
        if (topicId <= 0 || !NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val persisted = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_floor_remove",
                    buildJsonObject {
                        put("topicId", topicId)
                        put("persistNow", persistNow)
                    }
                )
            }.getOrNull() ?: return@synchronized null
            val out = (res["persisted"]?.takeUnless { it is JsonNull } as? JsonPrimitive)?.contentOrNull
            if (out != null) {
                myEpoch = persistGate.bump()
            }
            out
        }
        if (persisted != null) {
            persistSafe(myEpoch, persisted)
        }
    }

    fun clear(persist: Boolean = true) {
        if (!NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val persisted = synchronized(lock) {
            myEpoch = persistGate.bump()
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject(
                    "ug_floor_clear",
                    buildJsonObject { put("persist", persist) }
                )
            }.getOrNull() ?: return@synchronized null
            (res["persisted"]?.takeUnless { it is JsonNull } as? JsonPrimitive)?.contentOrNull
        }
        if (persisted != null) {
            persistSafe(myEpoch, persisted)
        }
    }

    fun export(): String {
        if (!NativeLindoCoreBridge.loaded) return ""
        return runCatching {
            NativeLindoCoreBridge.callSyncString("ug_floor_export")
        }.getOrDefault("")
    }

    fun restore(encoded: String?, persistNow: Boolean = false) {
        var myEpoch = 0L
        synchronized(lock) {
            myEpoch = persistGate.bump()
            if (NativeLindoCoreBridge.loaded) {
                runCatching {
                    NativeLindoCoreBridge.callSync(
                        "ug_floor_restore",
                        buildJsonObject { put("encoded", encoded?.let(::JsonPrimitive) ?: JsonNull) }
                    )
                }
            }
        }
        if (persistNow) {
            persistSafe(myEpoch, encoded.orEmpty())
        }
    }

    fun flushPendingPersist() {
        if (!NativeLindoCoreBridge.loaded) return
        var myEpoch = 0L
        val persisted = synchronized(lock) {
            val res = runCatching {
                NativeLindoCoreBridge.callSyncObject("ug_floor_flush_persist")
            }.getOrNull() ?: return@synchronized null
            val out = (res["persisted"]?.takeUnless { it is JsonNull } as? JsonPrimitive)?.contentOrNull
            if (out != null) {
                myEpoch = persistGate.bump()
            }
            out
        }
        if (persisted != null) {
            persistSafe(myEpoch, persisted)
        }
    }

    internal fun resetForTest() {
        synchronized(lock) {
            persistGate.bump()
            onPersist = null
            if (NativeLindoCoreBridge.loaded) {
                runCatching {
                    NativeLindoCoreBridge.callSync(
                        "ug_floor_clear",
                        buildJsonObject { put("persist", false) }
                    )
                }
            }
        }
    }
}

private fun clampResumeFloorFallback(floor: Int, highestPostNumber: Int): Int? {
    if (floor <= 1) return null
    val clamped = if (highestPostNumber > 0) minOf(floor, highestPostNumber) else floor
    return if (clamped > 1) clamped else null
}

private fun fallbackResolveTopicOpenFloor(
    explicitTargetFloor: Int?,
    isManualRetry: Boolean,
    bypassCache: Boolean,
    openTabFloor: Int?,
    rememberReadingFloor: Boolean,
    localLastViewedFloor: Int?,
    serverLastReadFloor: Int?,
    topicHighestPostNumber: Int
): TopicOpenFloorPlan {
    if (explicitTargetFloor != null && explicitTargetFloor > 0) {
        return TopicOpenFloorPlan(explicitTargetFloor, resumedFromHistory = false)
    }
    if (isManualRetry || bypassCache) {
        return TopicOpenFloorPlan(null, resumedFromHistory = false)
    }
    if (openTabFloor != null && openTabFloor > 1) {
        return TopicOpenFloorPlan(
            clampResumeFloorFallback(openTabFloor, topicHighestPostNumber),
            resumedFromHistory = false
        )
    }
    if (!rememberReadingFloor) {
        return TopicOpenFloorPlan(null, resumedFromHistory = false)
    }
    if (localLastViewedFloor != null) {
        if (localLastViewedFloor <= 1) {
            return TopicOpenFloorPlan(null, resumedFromHistory = false)
        }
        val target = clampResumeFloorFallback(localLastViewedFloor, topicHighestPostNumber)
        return TopicOpenFloorPlan(target, resumedFromHistory = target != null)
    }
    if (serverLastReadFloor != null && serverLastReadFloor > 1) {
        val target = clampResumeFloorFallback(serverLastReadFloor, topicHighestPostNumber)
        return TopicOpenFloorPlan(target, resumedFromHistory = target != null)
    }
    return TopicOpenFloorPlan(null, resumedFromHistory = false)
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
    if (!NativeLindoCoreBridge.loaded) {
        return fallbackResolveTopicOpenFloor(
            explicitTargetFloor,
            isManualRetry,
            bypassCache,
            openTabFloor,
            rememberReadingFloor,
            localLastViewedFloor,
            serverLastReadFloor,
            topicHighestPostNumber
        )
    }
    val res = runCatching {
        NativeLindoCoreBridge.callSyncObject(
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
    }.getOrNull() ?: return fallbackResolveTopicOpenFloor(
        explicitTargetFloor,
        isManualRetry,
        bypassCache,
        openTabFloor,
        rememberReadingFloor,
        localLastViewedFloor,
        serverLastReadFloor,
        topicHighestPostNumber
    )
    return TopicOpenFloorPlan(
        targetFloor = (res["targetFloor"]?.takeUnless { it is JsonNull } as? JsonPrimitive)?.intOrNull,
        resumedFromHistory = (res["resumedFromHistory"] as? JsonPrimitive)?.booleanOrNull ?: false
    )
}

internal fun resolveAnchorVisibleFloor(
    firstVisibleItemIndex: Int,
    firstVisibleItemScrollOffset: Int,
    firstLoadedFloor: Int?,
    visiblePostSlices: List<VisibleFloorSlice>,
    viewportStartOffset: Int = 0
): Int? {
    // M1: Pure zero-allocation Kotlin math on Compose scroll frame (eliminates 60fps JNI JSON round-trips).
    if (firstVisibleItemIndex == 0 && firstVisibleItemScrollOffset == 0 && firstLoadedFloor == 1) {
        return 1
    }
    if (visiblePostSlices.isEmpty()) {
        return if (firstVisibleItemIndex == 0 && firstLoadedFloor == 1) 1 else null
    }
    val lastIdx = visiblePostSlices.lastIndex
    for (i in visiblePostSlices.indices) {
        val slice = visiblePostSlices[i]
        if (i == lastIdx) return slice.floor
        val visiblePx = (slice.offsetPx + slice.sizePx) - viewportStartOffset
        if (visiblePx <= 0) continue
        val threshold = if (slice.sizePx > 0) minOf(slice.sizePx / 3, 48) else 0
        if (visiblePx >= threshold) return slice.floor
    }
    return visiblePostSlices.lastOrNull()?.floor
}
