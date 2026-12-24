package do_.linux.lindo.core.network

import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.EncodeHintType
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import do_.linux.lindo.core.NativeLindoCoreBridge
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

data class QrLoginPayload(
    val version: Int,
    val apiKey: String,
    val otp: String,
    val username: String,
    val expiresAtEpochMs: Long
) {
    fun isExpired(nowMs: Long = System.currentTimeMillis()): Boolean =
        expiresAtEpochMs > 0L && nowMs > expiresAtEpochMs
}

sealed class QrParseResult {
    data class Valid(val payload: QrLoginPayload) : QrParseResult()
    data class Invalid(val message: String) : QrParseResult()
}

/**
 * 跨设备扫码登录协议与编解码器（v2 协议，编解码委托 `crates/lindo-core` 单一权威）：
 * `lindo://qr-login?v=2&k=<api_key>&o=<otp>&u=<username>&exp=<unix_ms|0>`
 */
object QrLoginManager {
    const val CURRENT_VERSION: Int = 2
    const val QR_APPLICATION_NAME: String = "Lindo QR Login"

    private var lastCompletedOtp: String? = null
    private var pendingGrant: QrLoginPayload? = null
    private val revokeLock = Any()

    private fun fallbackEncodePayload(
        apiKey: String,
        otp: String,
        username: String,
        expiresAtEpochMs: Long
    ): String {
        val enc = { s: String -> java.net.URLEncoder.encode(s, "UTF-8") }
        return "lindo://qr-login?v=$CURRENT_VERSION&k=${enc(apiKey)}&o=${enc(otp)}&u=${enc(username)}&exp=${expiresAtEpochMs.coerceAtLeast(0L)}"
    }

    private fun fallbackParsePayload(raw: String, nowMs: Long): QrParseResult {
        val trimmed = raw.trim()
        if (!trimmed.startsWith("lindo://qr-login?", ignoreCase = true)) {
            return QrParseResult.Invalid("无效的登录二维码")
        }
        val query = trimmed.substringAfter('?', "")
        val params = LinkedHashMap<String, String>()
        for (part in query.split('&')) {
            val eq = part.indexOf('=')
            if (eq <= 0) continue
            val k = part.substring(0, eq).trim()
            val v = runCatching { java.net.URLDecoder.decode(part.substring(eq + 1), "UTF-8") }.getOrDefault("")
            params[k] = v
        }
        val ver = params["v"]?.toIntOrNull() ?: 0
        if (ver != CURRENT_VERSION) return QrParseResult.Invalid("不支持的登录二维码版本")
        val k = params["k"].orEmpty().trim()
        val o = params["o"].orEmpty().trim()
        val u = params["u"].orEmpty().trim()
        val exp = params["exp"]?.toLongOrNull() ?: 0L
        if (k.isEmpty() || o.isEmpty()) return QrParseResult.Invalid("登录二维码缺少必要凭证")
        val payload = QrLoginPayload(ver, k, o, u, exp)
        if (payload.isExpired(nowMs)) return QrParseResult.Invalid("登录二维码已过期，请重新生成")
        return QrParseResult.Valid(payload)
    }

    fun encodePayload(
        apiKey: String,
        otp: String,
        username: String,
        expiresAtEpochMs: Long = 0L
    ): String {
        if (!NativeLindoCoreBridge.loaded) {
            return fallbackEncodePayload(apiKey, otp, username, expiresAtEpochMs)
        }
        return NativeLindoCoreBridge.callSyncNullableString(
            "encode_qr_login_uri",
            buildJsonObject {
                put("apiKey", apiKey)
                put("otp", otp)
                put("username", username)
                put("expiresAtEpochMs", expiresAtEpochMs.coerceAtLeast(0L))
            }
        ) ?: fallbackEncodePayload(apiKey, otp, username, expiresAtEpochMs)
    }

    fun isQrLoginUri(raw: String?): Boolean {
        val clean = raw?.trim().orEmpty()
        if (!NativeLindoCoreBridge.loaded) {
            return clean.startsWith("lindo://qr-login?", ignoreCase = true)
        }
        return NativeLindoCoreBridge.callSyncBool(
            "is_qr_login_uri",
            buildJsonObject { put("uri", clean) },
            default = clean.startsWith("lindo://qr-login?", ignoreCase = true)
        )
    }

    fun parsePayload(raw: String, nowMs: Long = System.currentTimeMillis()): QrParseResult {
        if (!NativeLindoCoreBridge.loaded) {
            return fallbackParsePayload(raw, nowMs)
        }
        val result = NativeLindoCoreBridge.callSyncOrError(
            "parse_qr_login_uri",
            buildJsonObject {
                put("uri", raw)
                put("nowMs", nowMs)
            }
        )
        return result.fold(
            onSuccess = { el ->
                val obj = el as? kotlinx.serialization.json.JsonObject
                    ?: return@fold QrParseResult.Invalid("无效的登录二维码")
                QrParseResult.Valid(
                    QrLoginPayload(
                        version = (obj["version"] as? JsonPrimitive)?.intOrNull ?: CURRENT_VERSION,
                        apiKey = (obj["apiKey"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                        otp = (obj["otp"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                        username = (obj["username"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
                        expiresAtEpochMs = (obj["expiresAtEpochMs"] as? JsonPrimitive)?.longOrNull ?: 0L
                    )
                )
            },
            onFailure = { err ->
                QrParseResult.Invalid(err.message ?: "无效的登录二维码")
            }
        )
    }

    fun acceptScannedQrPayload(raw: String, nowMs: Long = System.currentTimeMillis()): Result<QrLoginPayload> {
        return when (val parsed = parsePayload(raw, nowMs)) {
            is QrParseResult.Invalid -> Result.failure(IllegalArgumentException(parsed.message))
            is QrParseResult.Valid -> {
                synchronized(revokeLock) {
                    if (pendingGrant?.otp == parsed.payload.otp || lastCompletedOtp == parsed.payload.otp) {
                        return Result.success(parsed.payload)
                    }
                    pendingGrant = parsed.payload
                }
                LinDoDiagnosticLogger.info(
                    DiagnosticCategory.AUTH,
                    "QrLogin",
                    "QR login payload accepted (claimedAccount=${LinDoDiagnosticLogger.accountTag(parsed.payload.username)})"
                )
                UserApiKeyAuthManager.acceptExternalOtpLogin(parsed.payload.otp)
                Result.success(parsed.payload)
            }
        }
    }

    internal fun takeRevokeKey(otp: String): String? = synchronized(revokeLock) {
        val grant = pendingGrant?.takeIf { it.otp == otp } ?: return@synchronized null
        pendingGrant = null
        lastCompletedOtp = grant.otp
        grant.apiKey
    }

    internal fun dismiss(otp: String?) = synchronized(revokeLock) {
        if (pendingGrant?.otp == otp) pendingGrant = null
    }

    internal fun resetForTest() {
        synchronized(revokeLock) {
            lastCompletedOtp = null
            pendingGrant = null
        }
    }

    fun encodeQrBooleanMatrix(content: String, quietZone: Int = 2): Array<BooleanArray> {
        val hints = mapOf(
            EncodeHintType.CHARACTER_SET to "UTF-8",
            EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
            EncodeHintType.MARGIN to quietZone.coerceAtLeast(0)
        )
        val matrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, 0, 0, hints)
        return Array(matrix.height) { y ->
            BooleanArray(matrix.width) { x -> matrix.get(x, y) }
        }
    }

    fun decodeQrFromArgbPixels(width: Int, height: Int, pixels: IntArray): String? {
        if (width <= 0 || height <= 0 || pixels.size < width * height) return null
        val source = RGBLuminanceSource(width, height, pixels)
        val reader = QRCodeReader()
        val hints = mapOf(
            DecodeHintType.TRY_HARDER to true,
            DecodeHintType.CHARACTER_SET to "UTF-8"
        )
        val bitmaps = listOf(
            BinaryBitmap(HybridBinarizer(source)),
            BinaryBitmap(GlobalHistogramBinarizer(source)),
            BinaryBitmap(HybridBinarizer(source.invert()))
        )
        for (bitmap in bitmaps) {
            val decoded = runCatching {
                reader.decode(bitmap, hints).text?.trim()?.takeIf { it.isNotEmpty() }
            }.getOrNull()
            if (decoded != null) return decoded
            reader.reset()
        }
        return null
    }
}
