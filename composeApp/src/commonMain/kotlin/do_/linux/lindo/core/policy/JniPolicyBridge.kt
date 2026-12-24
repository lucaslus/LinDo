// @contract
// Owned state:    none (stateless safe JNI/core sync dispatchers for Android/KMP)
// Inputs/Events:  safeJniVoid, safeJniObject, safeJniBool, safeJniInt, safeJniLong, safeJniString
// Forbidden:      business policy logic or swallowing caller cancellation
// Log tag:        [policy.jni_bridge]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.core.policy

import do_.linux.lindo.core.network.*
import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonObject


internal const val ANDROID_SCOPE = "android"

internal fun safeJniVoid(cmd: String, args: JsonObject = JsonObject(emptyMap())) {
    NativeLindoCoreBridge.callSync(cmd, args)
}

internal fun safeJniObject(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject =
    NativeLindoCoreBridge.callSyncObject(cmd, args)

internal fun safeJniBool(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Boolean = false): Boolean =
    NativeLindoCoreBridge.callSyncBool(cmd, args, default)

internal fun safeJniInt(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Int = 0): Int =
    NativeLindoCoreBridge.callSyncInt(cmd, args, default)

internal fun safeJniLong(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Long = 0L): Long =
    NativeLindoCoreBridge.callSyncLong(cmd, args, default)

internal fun safeJniNullableLong(cmd: String, args: JsonObject = JsonObject(emptyMap())): Long? =
    NativeLindoCoreBridge.callSyncNullableLong(cmd, args)

internal fun safeJniString(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: String = ""): String =
    NativeLindoCoreBridge.callSyncNullableString(cmd, args) ?: default

