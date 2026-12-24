package do_.linux.lindoui.foundations

import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock as jvmWithLock

private class DesktopPlatformLock : LindoPlatformLock {
    private val delegate = ReentrantLock()
    override fun <T> withLock(block: () -> T): T = delegate.jvmWithLock(block)
}

internal actual fun createLindoPlatformLock(): LindoPlatformLock = DesktopPlatformLock()
