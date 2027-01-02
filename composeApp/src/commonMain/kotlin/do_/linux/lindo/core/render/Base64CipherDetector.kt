// @contract
// Owned state:    stateless Base64 cipher detector & strict UTF-8 plaintext decoder
// Inputs/Events:  Base64CipherDetector.detectFromPlainText, detectFromRichRuns, tryDecodeToken
// Forbidden:      network I/O, false-positive matches on hex digests, camelCase identifiers, or URL paths
// Log tag:        [core.render.base64]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.core.render

import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi

internal data class DetectedBase64Snippet(
    val encoded: String,
    val decoded: String,
    val isUrl: Boolean
)

internal object Base64CipherDetector {
    private val STD_B64_RE = Regex("^[A-Za-z0-9+/]{12,}={0,2}$")
    private val URL_B64_RE = Regex("^[A-Za-z0-9_-]{16,}={0,2}$")
    private val CANDIDATE_SCAN_RE = Regex("[A-Za-z0-9+/_-]{12,}={0,2}")
    private val PURE_HEX_RE = Regex("^[0-9a-fA-F]+$")
    private val PURE_DIGITS_RE = Regex("^\\d+$")
    private val PURE_LOWER_RE = Regex("^[a-z]+$")
    private val PURE_UPPER_RE = Regex("^[A-Z]+$")
    private val URL_PREFIX_RE = Regex("^https?://\\S+$", RegexOption.IGNORE_CASE)

    private fun isAllowedDecodedCodePoint(cp: Int): Boolean {
        if (cp == 0x09 || cp == 0x0A || cp == 0x0D) return true
        if (cp in 0x20..0x7E) return true
        if (cp in 0x00A1..0x00BF || cp == 0x00D7 || cp == 0x00F7) return true
        if (cp in 0x2000..0x27FF) return true
        if (cp in 0x3000..0x303F) return true
        if (cp in 0x3400..0x9FFF) return true
        if (cp in 0xAC00..0xD7AF) return true
        if (cp in 0xF900..0xFAFF) return true
        if (cp in 0xFF00..0xFFEF) return true
        if (cp in 0x1F300..0x1FAFF) return true
        return false
    }

    private fun isCjkCodePoint(cp: Int): Boolean =
        cp in 0x3400..0x9FFF || cp in 0xF900..0xFAFF

    private fun isAsciiWordOrUrlChar(ch: Char): Boolean =
        ch in 'A'..'Z' ||
            ch in 'a'..'z' ||
            ch in '0'..'9' ||
            ch in ":/._?&=+#@%-[],;!'" + "\"() "

    private fun isHumanReadableDecodedText(decoded: String, original: String): Boolean {
        val trimmed = decoded.trim()
        if (trimmed.isEmpty() || trimmed == original) return false

        var codePointCount = 0
        var hasCjk = false
        var i = 0
        while (i < decoded.length) {
            val c1 = decoded[i]
            val cp: Int
            if (c1.isHighSurrogate() && i + 1 < decoded.length && decoded[i + 1].isLowSurrogate()) {
                cp = ((c1.code - 0xD800) shl 10) + (decoded[i + 1].code - 0xDC00) + 0x10000
                i += 2
            } else {
                cp = c1.code
                i += 1
            }
            if (!isAllowedDecodedCodePoint(cp)) return false
            if (isCjkCodePoint(cp)) hasCjk = true
            if (!c1.isWhitespace()) codePointCount += 1
        }
        if (codePointCount < 2) return false

        if (!hasCjk) {
            if (trimmed.length < 5) return false
            var cleanChars = 0
            var nonSpaceChars = 0
            for (ch in trimmed) {
                if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') continue
                nonSpaceChars += 1
                if (isAsciiWordOrUrlChar(ch)) cleanChars += 1
            }
            if (nonSpaceChars == 0 || cleanChars.toDouble() / nonSpaceChars.toDouble() < 0.82) {
                return false
            }
        }
        return true
    }

    @OptIn(ExperimentalEncodingApi::class)
    fun tryDecodeToken(rawToken: String): String? {
        val token = rawToken.trim()
        if (token.length !in 12..2048) return null
        val isStd = STD_B64_RE.matches(token)
        val isUrlSafe = !isStd && URL_B64_RE.matches(token)
        if (!isStd && !isUrlSafe) return null

        val unpadded = token.trimEnd('=')
        if (unpadded.length < 10) return null
        if (
            PURE_DIGITS_RE.matches(unpadded) ||
            PURE_LOWER_RE.matches(unpadded) ||
            PURE_UPPER_RE.matches(unpadded) ||
            PURE_HEX_RE.matches(unpadded)
        ) {
            return null
        }

        val hasPadding = token.endsWith('=')
        val hasPlusOrSlash = unpadded.any { it == '+' || it == '/' || it == '_' || it == '-' }
        val hasDigit = unpadded.any { it in '0'..'9' }
        val hasLetter = unpadded.any { it in 'A'..'Z' || it in 'a'..'z' }
        if (!hasPadding && !hasPlusOrSlash && !(hasDigit && hasLetter)) {
            return null
        }

        val rem = unpadded.length % 4
        if (rem == 1) return null
        if (!hasPadding && rem != 0 && unpadded.length < 16) return null

        val normalized = buildString(unpadded.length + 3) {
            for (ch in unpadded) {
                when (ch) {
                    '-' -> append('+')
                    '_' -> append('/')
                    else -> append(ch)
                }
            }
            if (rem != 0) {
                repeat(4 - rem) { append('=') }
            }
        }

        return runCatching {
            val bytes = Base64.Default.decode(normalized)
            val decoded = bytes.decodeToString(throwOnInvalidSequence = true)
            if (isHumanReadableDecodedText(decoded, token)) decoded.trim() else null
        }.getOrNull()
    }

    private fun isTokenBoundaryBefore(text: String, startIdx: Int): Boolean {
        if (startIdx <= 0) return true
        val prev = text[startIdx - 1]
        return !(prev in 'A'..'Z' || prev in 'a'..'z' || prev in '0'..'9' || prev in "+/_=:/.-?&#%")
    }

    private fun isTokenBoundaryAfter(text: String, endIdx: Int): Boolean {
        if (endIdx >= text.length) return true
        val next = text[endIdx]
        return !(next in 'A'..'Z' || next in 'a'..'z' || next in '0'..'9' || next in "+/_=.-")
    }

    fun detectFromPlainText(plainText: String, maxItems: Int = 6): List<DetectedBase64Snippet> {
        if (plainText.length < 12 || maxItems <= 0) return emptyList()
        val results = mutableListOf<DetectedBase64Snippet>()
        val seen = HashSet<String>()
        for (match in CANDIDATE_SCAN_RE.findAll(plainText)) {
            val start = match.range.first
            val end = match.range.last + 1
            if (!isTokenBoundaryBefore(plainText, start) || !isTokenBoundaryAfter(plainText, end)) {
                continue
            }
            val token = match.value
            if (!seen.add(token)) continue
            val decoded = tryDecodeToken(token) ?: continue
            results.add(
                DetectedBase64Snippet(
                    encoded = token,
                    decoded = decoded,
                    isUrl = URL_PREFIX_RE.matches(decoded)
                )
            )
            if (results.size >= maxItems) break
        }
        return results
    }

    fun detectFromRichRuns(runs: List<InlineRun>, maxItems: Int = 6): List<DetectedBase64Snippet> {
        if (runs.isEmpty() || maxItems <= 0) return emptyList()
        val combined = buildString {
            for (run in runs) {
                if (run.imageUrl != null) continue
                // Skip raw link label when it is itself an active http(s) URL
                if (run.href != null && run.text.trim().startsWith("http", ignoreCase = true)) {
                    append('\n')
                    continue
                }
                append(run.text)
                if (run.code) append('\n')
            }
        }
        return detectFromPlainText(combined, maxItems)
    }
}
