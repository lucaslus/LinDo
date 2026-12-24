// @contract
// Owned state:    none (stateless safe JNI/core sync dispatchers for Android/KMP)
// Inputs/Events:  safeJniVoid, safeJniObject, safeJniBool, safeJniInt, safeJniLong, safeJniString
// Forbidden:      business policy logic or swallowing caller cancellation
// Log tag:        [policy.jni_bridge]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.core.network

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.runUiSafeStateWrite
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.math.max


internal const val ANDROID_SCOPE = "android"

internal fun safeJniVoid(cmd: String, args: JsonObject = JsonObject(emptyMap())) {
    if (!NativeLindoCoreBridge.loaded) return
    runCatching { NativeLindoCoreBridge.callSync(cmd, args) }
}

internal fun safeJniObject(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject {
    if (!NativeLindoCoreBridge.loaded) return JsonObject(emptyMap())
    return runCatching { NativeLindoCoreBridge.callSyncObject(cmd, args) }.getOrDefault(JsonObject(emptyMap()))
}

internal fun safeJniBool(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Boolean = false): Boolean {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncBool(cmd, args, default) }.getOrDefault(default)
}

internal fun safeJniInt(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Int = 0): Int {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncInt(cmd, args, default) }.getOrDefault(default)
}

internal fun safeJniLong(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Long = 0L): Long {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncLong(cmd, args, default) }.getOrDefault(default)
}

internal fun safeJniNullableLong(cmd: String, args: JsonObject = JsonObject(emptyMap())): Long? {
    if (!NativeLindoCoreBridge.loaded) return null
    return runCatching { NativeLindoCoreBridge.callSyncNullableLong(cmd, args) }.getOrNull()
}

internal fun safeJniString(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: String = ""): String {
    if (!NativeLindoCoreBridge.loaded) return default
    return runCatching { NativeLindoCoreBridge.callSyncNullableString(cmd, args) ?: default }.getOrDefault(default)
}

