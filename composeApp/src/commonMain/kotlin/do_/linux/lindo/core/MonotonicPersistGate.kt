package do_.linux.lindo.core

import java.util.concurrent.atomic.AtomicLong

/**
 * Shared out-of-lock monotonic persistence coordinator used by local state stores
 * (`PinnedTopicsStore`, `TopicLastViewedFloorStore`, `ChatReadCoordinator`).
 *
 * Guarantees both:
 * 1. Disk/preference callbacks NEVER run while holding the store's in-memory state lock
 *    (eliminating AB-BA lock inversion and main-thread lock contention);
 * 2. Out-of-order concurrent snapshots are dropped monotonically (`epoch.get() != expectedEpoch`)
 *    and actual persistence invocations are serialized under a dedicated leaf lock so an older
 *    in-flight write can never overwrite a newer `clear()` / `restore()` / mutation.
 */
internal class MonotonicPersistGate {
    private val persistLock = Any()
    private val epoch = AtomicLong(0L)

    fun bump(): Long = epoch.incrementAndGet()

    fun persistIfLatest(expectedEpoch: Long, payload: String, sink: ((String) -> Unit)?) {
        synchronized(persistLock) {
            if (epoch.get() != expectedEpoch) return
            runCatching { sink?.invoke(payload) }
        }
    }
}
