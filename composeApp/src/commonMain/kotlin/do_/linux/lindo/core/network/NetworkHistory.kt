package do_.linux.lindo.core.network

import do_.linux.lindo.core.NativeLindoCoreBridge
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** Thin Kotlin wrapper over `crates/lindo-core` salted 24h `NetworkHistoryState` + platform atomic persistence. */
internal class NetworkHistory(
    raw: String?,
    now: Long,
    private val appBuild: Int,
    private val persist: (String) -> Unit
) : AutoCloseable {
    companion object {
        fun identity(
            wifi: String?,
            boot: Int?,
            handle: Long,
            iface: String?,
            gateways: List<String>,
            dns: List<String>,
            privateDns: Boolean,
            privateServer: String?
        ): String? = NativeLindoCoreBridge.callSyncNullableString(
            "ug_nethist_identity_android",
            buildJsonObject {
                put("wifi", wifi?.let(::JsonPrimitive) ?: JsonNull)
                put("boot", boot?.let(::JsonPrimitive) ?: JsonNull)
                put("handleId", handle)
                put("iface", iface?.let(::JsonPrimitive) ?: JsonNull)
                put("gateways", buildJsonArray { gateways.forEach { add(JsonPrimitive(it)) } })
                put("dns", buildJsonArray { dns.forEach { add(JsonPrimitive(it)) } })
                put("privateDns", privateDns)
                put("privateServer", privateServer?.let(::JsonPrimitive) ?: JsonNull)
            }
        )
    }

    private val handleId: Long = NativeLindoCoreBridge.callSyncLong(
        "ug_nethist_create",
        buildJsonObject {
            put("raw", raw?.let(::JsonPrimitive) ?: JsonNull)
            put("nowMs", now)
            put("appBuild", appBuild)
        }
    )
    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)

    fun key(identity: String): String = NativeLindoCoreBridge.callSyncString(
        "ug_nethist_key",
        buildJsonObject {
            put("handle", handleId)
            put("identity", identity)
        }
    )

    fun hint(key: String, at: Long): Boolean = NativeLindoCoreBridge.callSyncBool(
        "ug_nethist_hint",
        buildJsonObject {
            put("handle", handleId)
            put("key", key)
            put("nowMs", at)
        }
    )

    fun lastSuccess(key: String): Boolean? {
        val el = NativeLindoCoreBridge.callSync(
            "ug_nethist_last_success",
            buildJsonObject {
                put("handle", handleId)
                put("key", key)
            }
        )
        return if (el == null || el is JsonNull) null else (el as? JsonPrimitive)?.booleanOrNull
    }

    fun record(key: String, fake: Boolean, at: Long) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_nethist_record",
            buildJsonObject {
                put("handle", handleId)
                put("key", key)
                put("fake", fake)
                put("nowMs", at)
            }
        )
        val persisted = res["persisted"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
        if (persisted != null) {
            runCatching { persist(persisted) }
        }
    }

    fun success(key: String, ech: Boolean, at: Long) {
        val res = NativeLindoCoreBridge.callSyncObject(
            "ug_nethist_success",
            buildJsonObject {
                put("handle", handleId)
                put("key", key)
                put("ech", ech)
                put("nowMs", at)
            }
        )
        val persisted = res["persisted"]?.takeUnless { it is JsonNull }?.jsonPrimitive?.contentOrNull
        if (persisted != null) {
            runCatching { persist(persisted) }
        }
    }

    fun clear() {
        NativeLindoCoreBridge.callSync(
            "ug_nethist_clear",
            buildJsonObject { put("handle", handleId) }
        )
        persist("")
    }

    override fun close() {
        if (handleId > 0L && closed.compareAndSet(false, true)) {
            NativeLindoCoreBridge.callSync(
                "ug_nethist_destroy",
                buildJsonObject { put("handle", handleId) }
            )
        }
    }
}

internal object ForumProxy {
    fun applies(host: String, http: Boolean, socks: Boolean, pac: Boolean, bypass: String): Boolean =
        NativeLindoCoreBridge.callSyncBool(
            "ug_forum_proxy_applies",
            buildJsonObject {
                put("host", host)
                put("http", http)
                put("socks", socks)
                put("pac", pac)
                put("bypassEntries", buildJsonArray { add(JsonPrimitive(bypass)) })
            }
        )

    fun configured(host: String, platformHttp: Boolean = false, pac: Boolean = false, exclusions: String = ""): Boolean =
        applies(
            host,
            platformHttp || !System.getProperty("https.proxyHost").isNullOrBlank() || !System.getProperty("http.proxyHost").isNullOrBlank(),
            !System.getProperty("socksProxyHost").isNullOrBlank(),
            pac,
            listOfNotNull(exclusions, System.getProperty("http.nonProxyHosts"), System.getProperty("https.nonProxyHosts")).joinToString("|")
        )
}
