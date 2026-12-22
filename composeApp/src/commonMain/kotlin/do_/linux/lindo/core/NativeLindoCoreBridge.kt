package do_.linux.lindo.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File

internal object NativeLindoCoreBridge {
    private val json = Json { ignoreUnknownKeys = true }

    val loaded: Boolean
    val loadError: String

    init {
        var ok = false
        var errMsg = ""
        try {
            runCatching { System.loadLibrary("c++_shared") }
            val loadedByName = runCatching {
                System.loadLibrary("lindo_ech")
                true
            }.recoverCatching {
                System.loadLibrary("lindo_core")
                true
            }.getOrDefault(false)

            if (!loadedByName) {
                val hostLib = findHostBuiltLibrary()
                if (hostLib != null) {
                    System.load(hostLib.canonicalPath)
                } else {
                    error("liblindo_ech / liblindo_core not found in java.library.path or workspace target")
                }
            }

            // Verify exported JNI symbols actually resolve on the loaded binary.
            val probe = nativeCallSync("ug_is_fake_or_tun_ipv4", """{"ip":"198.18.0.2"}""")
            val parsed = json.parseToJsonElement(probe).jsonObject
            ok = parsed["ok"]?.jsonPrimitive?.booleanOrNull == true &&
                parsed["value"]?.jsonPrimitive?.booleanOrNull == true
            if (!ok) {
                errMsg = "lindo-core JNI probe returned ok=false (raw=$probe)"
            }
        } catch (t: Throwable) {
            errMsg = t.message ?: t::class.java.simpleName
            ok = false
        }
        loaded = ok
        loadError = errMsg
    }

    private fun findHostBuiltLibrary(): File? {
        val osName = (System.getProperty("os.name") ?: "").lowercase()
        val libNames = when {
            osName.contains("mac") || osName.contains("darwin") -> listOf("liblindo_core.dylib")
            osName.contains("win") -> listOf("lindo_core.dll")
            else -> listOf("liblindo_core.so")
        }
        var dir: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
        repeat(5) {
            val base = dir ?: return@repeat
            for (profile in listOf("debug", "release")) {
                for (name in libNames) {
                    val candidate = File(base, "crates/lindo-core/target/$profile/$name")
                    if (candidate.isFile) {
                        return candidate
                    }
                }
            }
            dir = base.parentFile
        }
        val envTargetDir = System.getenv("CARGO_TARGET_DIR")?.trim()?.takeIf { it.isNotEmpty() }
        if (envTargetDir != null) {
            val targetBase = File(envTargetDir)
            for (profile in listOf("debug", "release")) {
                for (name in libNames) {
                    val candidate = File(targetBase, "$profile/$name")
                    if (candidate.isFile) {
                        return candidate
                    }
                }
            }
        }
        return null
    }

    fun callSync(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonElement? {
        if (!loaded) return null
        return runCatching {
            val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
            val obj = json.parseToJsonElement(raw).jsonObject
            if (obj["ok"]?.jsonPrimitive?.booleanOrNull == true) {
                obj["value"] ?: JsonNull
            } else {
                null
            }
        }.getOrNull()
    }

    fun requireCallSync(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonElement {
        check(loaded) { "lindo-core JNI bridge not loaded (cmd=$cmd, err=$loadError)" }
        val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
        val obj = json.parseToJsonElement(raw).jsonObject
        val ok = obj["ok"]?.jsonPrimitive?.booleanOrNull == true
        if (!ok) {
            val err = obj["error"]?.jsonPrimitive?.contentOrNull ?: "unknown error"
            error("lindo-core JNI command failed (cmd=$cmd): $err")
        }
        return obj["value"] ?: JsonNull
    }

    fun callSyncOrError(cmd: String, args: JsonObject = JsonObject(emptyMap())): Result<JsonElement> {
        if (!loaded) {
            return Result.failure(IllegalStateException("lindo-core JNI bridge not loaded (cmd=$cmd, err=$loadError)"))
        }
        return runCatching {
            val raw = nativeCallSync(cmd, json.encodeToString(JsonObject.serializer(), args))
            val obj = json.parseToJsonElement(raw).jsonObject
            if (obj["ok"]?.jsonPrimitive?.booleanOrNull == true) {
                obj["value"] ?: JsonNull
            } else {
                throw IllegalArgumentException(obj["error"]?.jsonPrimitive?.contentOrNull ?: "unknown error")
            }
        }
    }

    fun callSyncBool(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Boolean = false): Boolean =
        (callSync(cmd, args) as? JsonPrimitive)?.booleanOrNull ?: default

    fun callSyncInt(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Int = 0): Int =
        (callSync(cmd, args) as? JsonPrimitive)?.intOrNull ?: default

    fun callSyncLong(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Long = 0L): Long =
        (callSync(cmd, args) as? JsonPrimitive)?.longOrNull ?: default

    fun callSyncDouble(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: Double = 0.0): Double =
        (callSync(cmd, args) as? JsonPrimitive)?.doubleOrNull ?: default

    fun callSyncString(cmd: String, args: JsonObject = JsonObject(emptyMap()), default: String = ""): String =
        (callSync(cmd, args) as? JsonPrimitive)?.contentOrNull ?: default

    fun callSyncNullableString(cmd: String, args: JsonObject = JsonObject(emptyMap())): String? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.contentOrNull
    }

    fun callSyncNullableInt(cmd: String, args: JsonObject = JsonObject(emptyMap())): Int? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.intOrNull
    }

    fun callSyncNullableLong(cmd: String, args: JsonObject = JsonObject(emptyMap())): Long? {
        val el = callSync(cmd, args)
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.longOrNull
    }

    fun callSyncObject(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonObject =
        (callSync(cmd, args) as? JsonObject) ?: JsonObject(emptyMap())

    fun callSyncArray(cmd: String, args: JsonObject = JsonObject(emptyMap())): JsonArray =
        (callSync(cmd, args) as? JsonArray) ?: JsonArray(emptyList())

    external fun nativeCallSync(cmd: String, argsJson: String): String
    external fun nativeSetForeground(active: Boolean)
    external fun nativeNotifyUiActivity(activityJson: String)
    external fun nativeNotifyNetworkChanged(networkSnapshotJson: String)
    external fun nativeCompleteWebViewCommand(reqId: Long, ok: Boolean, resultOrErrJson: String)
}
