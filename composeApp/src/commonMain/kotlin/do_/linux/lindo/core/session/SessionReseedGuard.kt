// @contract
// Owned state:    SessionReseedGuard (prevents stale cookie reseed racing session transitions)
// Inputs/Events:  reseed guard checks
// Forbidden:      logging out user on transient missing _t cookie
// Log tag:        [session.reseed_guard]
// Targeted test:  scripts/fast-verify.sh --compose-only --ui-tests CoreDomainBddContractTest

package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import io.ktor.client.request.get
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.json.*

/**
 * RFC 6265bis 4-元组 Cookie 实体 (`name`, `domain`, `path`, `hostOnly`)
 */

internal class SessionReseedGuard {
    // A denial can arrive while a request using the same account and cookie is in flight.
    // Compare and update under this guard's monitor, never across browser I/O.
    @Volatile var revision = 0L
        private set
    @Volatile private var mismatchedSession: Long? = null
    fun hasMismatch(session: Long) = mismatchedSession == session

    @Synchronized
    fun noteMismatch(session: Long) {
        if (session < (generation ?: session)) return
        mismatchedSession = session
        revision++
        pending.value = true
    }

    private var generation: Long? = null
    private var suspect: String? = null
    // Keep both the current and the one possible rotation fallback. Denying the
    // replacement must not make an explicitly rejected predecessor usable again.
    private val denied = linkedSetOf<String>()
    private var revoked: String? = null
    private val pending = MutableStateFlow(false)
    val checking: StateFlow<Boolean> get() = pending

    @Synchronized
    fun noteSuspect(token: String, session: Long, sessionDenied: Boolean = false) {
        if (session < (generation ?: session)) return
        if (generation != session) {
            generation = session
            revoked = null
            denied.clear()
        }
        revision++
        suspect = token
        if (sessionDenied) {
            denied.remove(token)
            denied.add(token)
            if (denied.size > 2) denied.remove(denied.first())
        }
        pending.value = true
    }

    @Synchronized
    fun noteRevoked(token: String, session: Long) {
        if (session < (generation ?: session)) return
        noteSuspect(token, session)
        revoked = token
    }

    @Synchronized
    fun noteConfirmed(
        token: String?,
        session: Long,
        identityConfirmed: Boolean = false,
        rotatedFrom: String? = null
    ) {
        if (hasMismatch(session)) {
            if (!identityConfirmed) return
            mismatchedSession = null
            pending.value = generation == session && suspect != null && token != null &&
                (suspect == token || (rotatedFrom != null && suspect == rotatedFrom))
        }
        val matchesSuspect = suspect == token ||
            (rotatedFrom != null && suspect == rotatedFrom && revoked != rotatedFrom)
        if (token != null && generation == session && revoked != token &&
            (matchesSuspect || (identityConfirmed && suspect != null && token !in denied))
        ) {
            if (rotatedFrom != null) denied.remove(rotatedFrom)
            suspect = null
            denied.remove(token)
            pending.value = false
        }
    }

    // A private endpoint denial or a missing browser cookie pauses routine restores.
    // Only the session endpoint may test the saved credential. Never reinsert it after
    // that endpoint rejected it or when the server explicitly signalled logout.
    @Synchronized
    fun canRestore(token: String, session: Long, forSessionProbe: Boolean = false): Boolean =
        !hasMismatch(session) &&
            (generation != session || (token != revoked && token !in denied && (token != suspect || forSessionProbe)))

    @Synchronized
    fun canAcceptRotatedTokenForProbe(
        token: String,
        session: Long,
        allowMismatch: Boolean = false
    ): Boolean =
        (allowMismatch || !hasMismatch(session)) &&
            (generation != session || token != revoked)

    @Synchronized
    fun reset() {
        revision++
        mismatchedSession = null
        generation = null
        suspect = null
        denied.clear()
        revoked = null
        pending.value = false
    }
}

