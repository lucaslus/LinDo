package do_.linux.lindo.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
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
            val probe = nativeCallSync("is_qr_login_uri", """{"uri":"lindo://qr-login?v=2"}""")
            val parsed = json.parseToJsonElement(probe).jsonObject
            ok = parsed["ok"]?.jsonPrimitive?.booleanOrNull == true
            if (!ok) {
                errMsg = "lindo-core JNI probe returned ok=false"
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

    external fun nativeCallSync(cmd: String, argsJson: String): String
    external fun nativeSetForeground(active: Boolean)
    external fun nativeNotifyUiActivity(activityJson: String)
    external fun nativeNotifyNetworkChanged(networkSnapshotJson: String)
    external fun nativeCompleteWebViewCommand(reqId: Long, ok: Boolean, resultOrErrJson: String)
}
