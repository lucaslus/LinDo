package do_.linux.lindo

import android.content.SharedPreferences
import do_.linux.lindo.core.cf.CookieSentinel
import do_.linux.lindo.core.network.SavedAccounts
import do_.linux.lindo.core.session.UserApiKeyAuthManager
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.GeneralSecurityException
import java.security.KeyFactory
import java.security.ProviderException
import java.security.UnrecoverableKeyException
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class KeystorePreferencesClassifierTest {

    private class FakeBackingEditor : SharedPreferences.Editor {
        val stagedStrings = linkedMapOf<String, String?>()
        var committed = false
        var applied = false

        override fun putString(key: String?, value: String?): SharedPreferences.Editor {
            if (key != null) stagedStrings[key] = value
            return this
        }
        override fun putStringSet(key: String?, values: MutableSet<String>?) = this
        override fun putInt(key: String?, value: Int) = this
        override fun putLong(key: String?, value: Long) = this
        override fun putFloat(key: String?, value: Float) = this
        override fun putBoolean(key: String?, value: Boolean) = this
        override fun remove(key: String?) = this
        override fun clear() = this
        override fun commit(): Boolean {
            committed = true
            return true
        }
        override fun apply() {
            applied = true
        }
    }

    @Test
    fun transientKeystoreProviderErrorsPreserveStoredCredentials() {
        assertEquals(
            KeystoreDecryptErrorAction.PRESERVE_ENTRY_TRANSIENT,
            classifyKeystoreDecryptError(ProviderException("Keystore operation failed: daemon busy"))
        )
        assertEquals(
            KeystoreDecryptErrorAction.PRESERVE_ENTRY_TRANSIENT,
            classifyKeystoreDecryptError(GeneralSecurityException("Temporary TEE error"))
        )
        assertEquals(
            KeystoreDecryptErrorAction.PRESERVE_ENTRY_TRANSIENT,
            classifyKeystoreDecryptError(null)
        )
    }

    @Test
    fun unrecoverableKeyErrorsResetKeyAliasAndEntry() {
        assertEquals(
            KeystoreDecryptErrorAction.DELETE_KEY_AND_REMOVE_ENTRY,
            classifyKeystoreDecryptError(UnrecoverableKeyException("key missing"))
        )
        assertEquals(
            KeystoreDecryptErrorAction.DELETE_KEY_AND_REMOVE_ENTRY,
            classifyKeystoreDecryptError(ProviderException("wrapped", UnrecoverableKeyException("invalidated")))
        )
    }

    @Test
    fun corruptCiphertextRemovesEntryWithoutDeletingValidKeyAlias() {
        assertEquals(
            KeystoreDecryptErrorAction.REMOVE_ENTRY_ONLY,
            classifyKeystoreDecryptError(AEADBadTagException("MAC check failed"))
        )
        assertEquals(
            KeystoreDecryptErrorAction.REMOVE_ENTRY_ONLY,
            classifyKeystoreDecryptError(IllegalArgumentException("bad base64"))
        )
    }

    @Test
    fun guardedEditorChainedFluentCallsKeepEncryptingAndAbortOnSecretWriteFailure() {
        // 1. Chaining putBoolean/putLong/remove before putString(secret) MUST still encrypt the secret!
        val backingOk = FakeBackingEditor()
        val okEditor = KeystoreGuardedEditor(
            editor = backingOk,
            secretKeys = setOf("raw_cookies", "pending_rsa_priv_b64"),
            encryptSecret = { _, v -> Result.success("keystore:v1:ENC($v)") }
        )
        val committedOk = okEditor
            .putBoolean("flag", true)
            .putLong("created_at", 12345L)
            .remove("old_key")
            .putString("raw_cookies", "_t=secret_token")
            .putString("plain_key", "plain_val")
            .commit()
        assertTrue(committedOk)
        assertTrue(backingOk.committed)
        assertEquals("keystore:v1:ENC(_t=secret_token)", backingOk.stagedStrings["raw_cookies"])
        assertEquals("plain_val", backingOk.stagedStrings["plain_key"])

        // 2. Chaining putLong/putString(plain) AFTER a failed secret encryption MUST still abort commit()!
        val backingFailCommit = FakeBackingEditor()
        val failCommitEditor = KeystoreGuardedEditor(
            editor = backingFailCommit,
            secretKeys = setOf("pending_rsa_priv_b64", "pending_rsa_nonce"),
            encryptSecret = { _, _ -> Result.failure(ProviderException("TEE locked")) }
        )
        val committedFail = failCommitEditor
            .putString("pending_rsa_priv_b64", "priv_key")
            .putString("pending_rsa_nonce", "nonce")
            .putLong("pending_rsa_created_at", 999L)
            .putString("client_id", "cid-1")
            .commit()
        assertFalse(committedFail)
        assertFalse(backingFailCommit.committed)

        // 3. Same for apply() after chained fluent calls!
        val backingFailApply = FakeBackingEditor()
        val failApplyEditor = KeystoreGuardedEditor(
            editor = backingFailApply,
            secretKeys = setOf("raw_cookies"),
            encryptSecret = { _, _ -> Result.failure(ProviderException("TEE locked")) }
        )
        failApplyEditor
            .putInt("x", 1)
            .putString("raw_cookies", "_t=secret")
            .putFloat("y", 2f)
            .apply()
        assertFalse(backingFailApply.applied)
    }

    private class InMemorySharedPreferences : SharedPreferences {
        val data = linkedMapOf<String, Any?>()

        override fun getAll(): MutableMap<String, *> = LinkedHashMap(data)
        override fun getString(key: String?, defValue: String?): String? =
            if (key != null && data.containsKey(key)) data[key] as? String else defValue
        @Suppress("UNCHECKED_CAST")
        override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? =
            if (key != null && data.containsKey(key)) data[key] as? MutableSet<String> else defValues
        override fun getInt(key: String?, defValue: Int): Int = (data[key] as? Int) ?: defValue
        override fun getLong(key: String?, defValue: Long): Long = (data[key] as? Long) ?: defValue
        override fun getFloat(key: String?, defValue: Float): Float = (data[key] as? Float) ?: defValue
        override fun getBoolean(key: String?, defValue: Boolean): Boolean = (data[key] as? Boolean) ?: defValue
        override fun contains(key: String?): Boolean = key != null && data.containsKey(key)
        override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}

        override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
            private val updates = linkedMapOf<String, Any?>()
            private val removals = linkedSetOf<String>()
            private var clearAll = false

            override fun putString(key: String?, value: String?) = apply {
                if (key != null) {
                    if (value == null) removals += key else updates[key] = value
                }
            }
            override fun putStringSet(key: String?, values: MutableSet<String>?) = apply {
                if (key != null) {
                    if (values == null) removals += key else updates[key] = values
                }
            }
            override fun putInt(key: String?, value: Int) = apply { if (key != null) updates[key] = value }
            override fun putLong(key: String?, value: Long) = apply { if (key != null) updates[key] = value }
            override fun putFloat(key: String?, value: Float) = apply { if (key != null) updates[key] = value }
            override fun putBoolean(key: String?, value: Boolean) = apply { if (key != null) updates[key] = value }
            override fun remove(key: String?) = apply { if (key != null) removals += key }
            override fun clear() = apply { clearAll = true }

            override fun commit(): Boolean {
                if (clearAll) data.clear()
                removals.forEach { data.remove(it) }
                data.putAll(updates)
                return true
            }

            override fun apply() {
                commit()
            }
        }
    }

    @Test
    fun transientDecryptFailureTracksUnreadableKeysAndPreventsWipeOrOverwriteUntilRecoveredOrCleared() {
        val backing = InMemorySharedPreferences()
        backing.data["raw_cookies"] = "keystore:v1:ENC(_t=precious_token; _forum_session=fs1)"
        backing.data["api_key"] = "keystore:v1:ENC(user_api_key_secret)"
        backing.data["saved_accounts"] = "keystore:v1:ENC({\"sessions\":[{\"username\":\"lucas\"}]})"
        backing.data["username"] = "lucas"

        var keystoreAvailable = false
        val prefs = KeystorePreferences.createForTest(
            backing = backing,
            encryptRaw = { plain, _ ->
                if (!keystoreAvailable) throw ProviderException("Keystore daemon busy")
                "keystore:v1:ENC($plain)"
            },
            decryptRaw = { stored ->
                if (!keystoreAvailable) throw ProviderException("Keystore daemon busy")
                stored.removePrefix("keystore:v1:ENC(").removeSuffix(")")
            }
        )

        // 1. Cold-start read hits transient error -> returns defValue, preserves ciphertexts, marks keys unreadable
        assertEquals("", prefs.getString("raw_cookies", ""))
        assertEquals(null, prefs.getString("api_key", null))
        assertEquals(null, prefs.getString("saved_accounts", null))
        assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))
        assertTrue(prefs.isTransientlyUnreadable("saved_accounts"))
        assertEquals("keystore:v1:ENC(_t=precious_token; _forum_session=fs1)", backing.data["raw_cookies"])
        assertEquals("keystore:v1:ENC(user_api_key_secret)", backing.data["api_key"])
        assertEquals("keystore:v1:ENC({\"sessions\":[{\"username\":\"lucas\"}]})", backing.data["saved_accounts"])

        // 2. Subsequent background persist (remove raw_cookies, putString api_key=null, overwrite saved_accounts=[]) MUST NOT wipe!
        assertTrue(
            prefs.edit()
                .remove("raw_cookies")
                .putString("api_key", null)
                .putString("saved_accounts", "{\"sessions\":[]}")
                .putString("client_id", "cid-keep")
                .commit()
        )
        assertEquals("keystore:v1:ENC(_t=precious_token; _forum_session=fs1)", backing.data["raw_cookies"])
        assertEquals("keystore:v1:ENC(user_api_key_secret)", backing.data["api_key"])
        assertEquals("keystore:v1:ENC({\"sessions\":[{\"username\":\"lucas\"}]})", backing.data["saved_accounts"])
        assertEquals("cid-keep", backing.data["client_id"])

        // clear() must also be refused while transient secrets are protected
        assertFalse(prefs.edit().clear().commit())
        assertEquals("keystore:v1:ENC(_t=precious_token; _forum_session=fs1)", backing.data["raw_cookies"])

        // 3. Keystore recovers -> getString decrypts and clears transient flag automatically
        keystoreAvailable = true
        assertEquals("_t=precious_token; _forum_session=fs1", prefs.getString("raw_cookies", ""))
        assertFalse(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))

        // 4. Explicit logout/login clears transient flags and allows removing/updating secrets
        prefs.clearTransientUnreadable("api_key", "saved_accounts")
        assertFalse(prefs.isTransientlyUnreadable("api_key"))
        assertTrue(prefs.edit().remove("api_key").putString("raw_cookies", "_t=fresh_login").commit())
        assertFalse(backing.data.containsKey("api_key"))
        assertEquals("keystore:v1:ENC(_t=fresh_login)", backing.data["raw_cookies"])
    }

    @Test
    fun audioPrepareGateDedupesRapidDoubleTapAndInvalidatesStalePrepareSeq() {
        val gate = AndroidAudioPrepareGate()
        val urlA = "https://linux.do/uploads/audio/a.mp3"
        val urlB = "https://linux.do/uploads/audio/b.mp3"

        // First tap starts prepare #1
        assertFalse(gate.shouldIgnoreTap(urlA, isPreparing = false))
        val seq1 = gate.beginPrepare(urlA)
        assertTrue(gate.isCurrent(seq1, urlA))

        // Rapid second tap on same URL while still preparing MUST be ignored (no 2nd MediaPlayer created)
        assertTrue(gate.shouldIgnoreTap(urlA, isPreparing = true))

        // Tapping a different URL while preparing is NOT ignored and invalidates seq1
        assertFalse(gate.shouldIgnoreTap(urlB, isPreparing = true))
        gate.invalidate()
        assertFalse(gate.isCurrent(seq1, urlA))
        val seq2 = gate.beginPrepare(urlB)
        assertTrue(seq2 > seq1)
        assertFalse(gate.isCurrent(seq1, urlA))
        assertTrue(gate.isCurrent(seq2, urlB))

        // Releasing player invalidates seq2 so any late IO/onPrepared callback cannot attach or leak
        gate.invalidate()
        assertFalse(gate.isCurrent(seq2, urlB))
    }

    @Test
    fun coldStartDefersGhostProfileWhenSecretsTransientlyUnreadableAndRecoversOnResume() {
        // When both raw_cookies & api_key fail transiently with no live WebView _t,
        // restoring plaintext username alone would create a ghost authorized state -> 403 -> logout wipe.
        assertFalse(
            shouldRestoreProfileDuringKeystoreTransient(
                hasLiveCredentials = false,
                hasTransientSessionSecretError = true
            )
        )
        // If live WebView _t or apiKey exists, restoring profile is safe.
        assertTrue(
            shouldRestoreProfileDuringKeystoreTransient(
                hasLiveCredentials = true,
                hasTransientSessionSecretError = true
            )
        )
        // Normal healthy boot with no transient error restores profile as usual.
        assertTrue(
            shouldRestoreProfileDuringKeystoreTransient(
                hasLiveCredentials = false,
                hasTransientSessionSecretError = false
            )
        )

        // onResume recovery runs once transient error clears AND no live credentials exist yet
        assertTrue(
            shouldRestoreSessionAfterTransientRecovery(
                hasLiveCredentials = false,
                stillHasTransientError = false,
                recoveredCookies = "_t=recovered_token",
                recoveredApiKey = null
            )
        )
        assertTrue(
            shouldRestoreSessionAfterTransientRecovery(
                hasLiveCredentials = false,
                stillHasTransientError = false,
                recoveredCookies = "",
                recoveredApiKey = "recovered_api_key"
            )
        )
        // Must not re-run restore if live credentials already exist or transient error persists or nothing recovered
        assertFalse(
            shouldRestoreSessionAfterTransientRecovery(
                hasLiveCredentials = true,
                stillHasTransientError = false,
                recoveredCookies = "_t=recovered_token",
                recoveredApiKey = null
            )
        )
        assertFalse(
            shouldRestoreSessionAfterTransientRecovery(
                hasLiveCredentials = false,
                stillHasTransientError = true,
                recoveredCookies = "_t=recovered_token",
                recoveredApiKey = null
            )
        )
        assertFalse(
            shouldRestoreSessionAfterTransientRecovery(
                hasLiveCredentials = false,
                stillHasTransientError = false,
                recoveredCookies = "",
                recoveredApiKey = null
            )
        )
    }

    @Test
    fun incomingAuthDeepLinkPreservesTransientSessionSecretsUntilAuthorized() {
        val backing = InMemorySharedPreferences()
        backing.data["raw_cookies"] = "keystore:v1:ENC(_t=saved_token; _forum_session=fs1)"
        backing.data["api_key"] = "keystore:v1:ENC(saved_api_key)"
        backing.data["pending_rsa_priv_b64"] = "keystore:v1:ENC(rsa_priv)"
        backing.data["pending_rsa_nonce"] = "keystore:v1:ENC(rsa_nonce)"

        val prefs = KeystorePreferences.createForTest(
            backing = backing,
            encryptRaw = { _, _ -> throw ProviderException("Keystore daemon busy") },
            decryptRaw = { throw ProviderException("Keystore daemon busy") }
        )
        assertEquals("", prefs.getString("raw_cookies", ""))
        assertEquals(null, prefs.getString("api_key", null))
        assertEquals(null, prefs.getString("pending_rsa_priv_b64", null))
        assertEquals(null, prefs.getString("pending_rsa_nonce", null))
        assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))
        assertTrue(prefs.isTransientlyUnreadable("pending_rsa_priv_b64"))
        assertTrue(prefs.isTransientlyUnreadable("pending_rsa_nonce"))

        var persistCalls = 0
        // QR deep link before authorization must not clear any transient secret flags or persist.
        finalizeIncomingAuthDeepLink(
            clearPendingRsa = false,
            isAuthorized = false,
            prefs = prefs,
            persistSession = { persistCalls++ }
        )
        assertEquals(0, persistCalls)
        assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))
        assertTrue(prefs.isTransientlyUnreadable("pending_rsa_priv_b64"))
        assertTrue(prefs.isTransientlyUnreadable("pending_rsa_nonce"))

        // OTP auth_redirect before authorization may clear & remove consumed pending RSA entries only,
        // never session secrets or persist.
        finalizeIncomingAuthDeepLink(
            clearPendingRsa = true,
            isAuthorized = false,
            prefs = prefs,
            persistSession = { persistCalls++ }
        )
        assertEquals(0, persistCalls)
        assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))
        assertFalse(prefs.isTransientlyUnreadable("pending_rsa_priv_b64"))
        assertFalse(prefs.isTransientlyUnreadable("pending_rsa_nonce"))
        assertFalse(backing.data.containsKey("pending_rsa_priv_b64"))
        assertFalse(backing.data.containsKey("pending_rsa_nonce"))
        assertEquals("keystore:v1:ENC(_t=saved_token; _forum_session=fs1)", backing.data["raw_cookies"])
        assertEquals("keystore:v1:ENC(saved_api_key)", backing.data["api_key"])

        // Once actually authorized (e.g. API key grant or already-signed-in session), persist runs while still
        // preserving transiently unreadable session secrets until explicitly cleared on auth write.
        finalizeIncomingAuthDeepLink(
            clearPendingRsa = true,
            isAuthorized = true,
            prefs = prefs,
            persistSession = { persistCalls++ }
        )
        assertEquals(1, persistCalls)
        assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
        assertTrue(prefs.isTransientlyUnreadable("api_key"))
        assertEquals("keystore:v1:ENC(_t=saved_token; _forum_session=fs1)", backing.data["raw_cookies"])
        assertEquals("keystore:v1:ENC(saved_api_key)", backing.data["api_key"])
    }

    @Test
    fun otpAuthRedirectDoesNotTriggerPersistSessionBeforeAuthorizationWhileApiKeyGrantDoes() {
        val savedPersistSession = UserApiKeyAuthManager.onPersistSession
        val savedPersistPendingKey = UserApiKeyAuthManager.onPersistPendingKey
        val savedLogoutClear = UserApiKeyAuthManager.onLogoutPlatformClear
        val savedAuthChanged = UserApiKeyAuthManager.onAuthStateChanged
        try {
            SavedAccounts.resetForTest()
            UserApiKeyAuthManager.onPersistSession = null
            UserApiKeyAuthManager.onPersistPendingKey = null
            UserApiKeyAuthManager.onLogoutPlatformClear = null
            UserApiKeyAuthManager.onAuthStateChanged = null
            UserApiKeyAuthManager.logout()
            CookieSentinel.clearAll()

            val backing = InMemorySharedPreferences()
            backing.data["raw_cookies"] = "keystore:v1:ENC(_t=saved_token; _forum_session=fs1)"
            backing.data["api_key"] = "keystore:v1:ENC(saved_api_key)"
            var keystoreAvailable = false
            val prefs = KeystorePreferences.createForTest(
                backing = backing,
                encryptRaw = { plain, _ ->
                    if (!keystoreAvailable) throw ProviderException("Keystore daemon busy")
                    "keystore:v1:ENC($plain)"
                },
                decryptRaw = { stored ->
                    if (!keystoreAvailable) throw ProviderException("Keystore daemon busy")
                    stored.removePrefix("keystore:v1:ENC(").removeSuffix(")")
                }
            )
            assertEquals("", prefs.getString("raw_cookies", ""))
            assertEquals(null, prefs.getString("api_key", null))
            assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
            assertTrue(prefs.isTransientlyUnreadable("api_key"))

            var persistSessionCalls = 0
            UserApiKeyAuthManager.onPersistPendingKey = { pkB64, nonce ->
                if (!pkB64.isNullOrBlank() || !nonce.isNullOrBlank()) {
                    prefs.clearTransientUnreadable("pending_rsa_priv_b64", "pending_rsa_nonce")
                }
                prefs.edit()
                    .putString("pending_rsa_priv_b64", pkB64)
                    .putString("pending_rsa_nonce", nonce)
                    .commit()
            }
            UserApiKeyAuthManager.onPersistSession = { _, apiKey ->
                persistSessionCalls++
                if (!apiKey.isNullOrBlank()) {
                    prefs.clearTransientUnreadable("api_key")
                }
            }

            fun encryptWithAuthUrl(authUrl: String, plainText: String): String {
                val encodedPub = authUrl.substringAfter('?').split('&')
                    .first { it.startsWith("public_key=") }
                    .substringAfter("public_key=")
                    .let { URLDecoder.decode(it, "UTF-8") }
                val der = encodedPub
                    .replace("-----BEGIN PUBLIC KEY-----", "")
                    .replace("-----END PUBLIC KEY-----", "")
                    .replace("\\s+".toRegex(), "")
                val pubKey = KeyFactory.getInstance("RSA")
                    .generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(der)))
                val cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding").apply {
                    init(Cipher.ENCRYPT_MODE, pubKey)
                }
                return Base64.getEncoder().encodeToString(cipher.doFinal(plainText.toByteArray(Charsets.UTF_8)))
            }

            // 1. OTP-only auth_redirect must NOT call onPersistSession or clear transient raw_cookies/api_key.
            val (otpAuthUrl, otpNonce) = UserApiKeyAuthManager.generateAuthorizationUrl(scopes = "one_time_password")
            val otpPayload = """{"key":"otp_scoped_key","nonce":"$otpNonce"}"""
            val otpRedirect = "discourse://auth_redirect" +
                "?payload=${URLEncoder.encode(encryptWithAuthUrl(otpAuthUrl, otpPayload), "UTF-8")}" +
                "&oneTimePassword=${URLEncoder.encode(encryptWithAuthUrl(otpAuthUrl, "otp_code_123"), "UTF-8")}"
            assertTrue(UserApiKeyAuthManager.handleAuthRedirectUri(otpRedirect))
            assertFalse(UserApiKeyAuthManager.isAuthorized())
            assertEquals("otp_code_123", UserApiKeyAuthManager.consumePendingOtpToken())
            assertEquals(0, persistSessionCalls)
            assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
            assertTrue(prefs.isTransientlyUnreadable("api_key"))

            finalizeIncomingAuthDeepLink(
                clearPendingRsa = true,
                isAuthorized = UserApiKeyAuthManager.isAuthorized(),
                prefs = prefs,
                persistSession = { persistSessionCalls++ }
            )
            assertEquals(0, persistSessionCalls)
            assertEquals("keystore:v1:ENC(_t=saved_token; _forum_session=fs1)", backing.data["raw_cookies"])
            assertEquals("keystore:v1:ENC(saved_api_key)", backing.data["api_key"])

            // 2. API-key grant (scopes = "read") authorizes immediately, invokes onPersistSession,
            //    and clears only api_key while keeping transiently unreadable raw_cookies protected.
            keystoreAvailable = true
            val (apiAuthUrl, apiNonce) = UserApiKeyAuthManager.generateAuthorizationUrl(scopes = "read")
            val apiPayload = """{"key":"granted_api_key","nonce":"$apiNonce"}"""
            val apiRedirect = "discourse://auth_redirect?payload=${URLEncoder.encode(encryptWithAuthUrl(apiAuthUrl, apiPayload), "UTF-8")}"
            assertTrue(UserApiKeyAuthManager.handleAuthRedirectUri(apiRedirect))
            assertTrue(UserApiKeyAuthManager.isAuthorized())
            assertEquals("granted_api_key", UserApiKeyAuthManager.getApiKey())
            assertEquals(1, persistSessionCalls)
            assertFalse(prefs.isTransientlyUnreadable("api_key"))
            assertTrue(prefs.isTransientlyUnreadable("raw_cookies"))
            assertNull(UserApiKeyAuthManager.consumePendingOtpToken())
        } finally {
            UserApiKeyAuthManager.onPersistSession = null
            UserApiKeyAuthManager.onPersistPendingKey = null
            UserApiKeyAuthManager.onLogoutPlatformClear = null
            UserApiKeyAuthManager.onAuthStateChanged = null
            UserApiKeyAuthManager.logout()
            CookieSentinel.clearAll()
            SavedAccounts.resetForTest()
            UserApiKeyAuthManager.onPersistSession = savedPersistSession
            UserApiKeyAuthManager.onPersistPendingKey = savedPersistPendingKey
            UserApiKeyAuthManager.onLogoutPlatformClear = savedLogoutClear
            UserApiKeyAuthManager.onAuthStateChanged = savedAuthChanged
        }
    }

    @Test
    fun preloadedWebUserGuardBlocksStaleGenerationAccountSwitchAndMissingAuthCookie() {
        assertTrue(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = false,
                rawCookies = "cf_clearance=ok; _t=real_session_token; _forum_session=fs1",
                accountTransportBlocked = false,
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        // Stale session generation (logout or account switch occurred while cookie IO was in flight)
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 6L,
                accountSwitchBusy = false,
                rawCookies = "_t=real_session_token",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        // Stale WebView generation (delayed callback from destroyed pre-switch apiWebView after switch completed)
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 6L,
                currentGeneration = 6L,
                accountSwitchBusy = false,
                rawCookies = "_t=real_session_token",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 3L
            )
        )
        // Active account switch in progress
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = true,
                rawCookies = "_t=real_session_token",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        // Failed account-switch rollback left transport blocked after busy cleared
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = false,
                rawCookies = "_t=real_session_token",
                accountTransportBlocked = true,
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        // Missing _t cookie (e.g. logout cleared browser cookies before cookie IO read)
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = false,
                rawCookies = "cf_clearance=ok; _forum_session=fs1",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = false,
                rawCookies = "",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
        // Placeholder demo token must never count as a live auth cookie
        assertFalse(
            shouldApplyPreloadedWebUser(
                capturedGeneration = 5L,
                currentGeneration = 5L,
                accountSwitchBusy = false,
                rawCookies = "_t=demo_session_token",
                boundWebViewGeneration = 2L,
                currentWebViewGeneration = 2L
            )
        )
    }
}
