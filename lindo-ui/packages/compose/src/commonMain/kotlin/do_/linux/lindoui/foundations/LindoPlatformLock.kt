package do_.linux.lindoui.foundations

/**
 * Pure Kotlin Multiplatform lock abstraction so `commonMain` never touches JVM-only `synchronized(...)`.
 */
internal interface LindoPlatformLock {
    fun <T> withLock(block: () -> T): T
}

internal expect fun createLindoPlatformLock(): LindoPlatformLock
