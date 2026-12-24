package do_.linux.lindoui.foundations

import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock as jvmWithLock

private class AndroidPlatformLock : LindoPlatformLock {
    private val delegate = ReentrantLock()
    override fun <T> withLock(block: () -> T): T = delegate.jvmWithLock(block)
}

internal actual fun createLindoPlatformLock(): LindoPlatformLock = AndroidPlatformLock()
