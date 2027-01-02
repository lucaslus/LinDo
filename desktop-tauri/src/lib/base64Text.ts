// @contract
// Owned state:    stateless pure Base64 cipher detector & UTF-8 text decoder
// Inputs/Events:  detectBase64SnippetsFromHtml, detectBase64SnippetsFromText
// Forbidden:      network I/O, mutating DOM, false-positive matches on hex hashes or URL paths
// Log tag:        [desktop.base64]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/base64AndUxEnhancements.test.ts

export interface DetectedBase64Snippet {
  encoded: string;
  decoded: string;
  isUrl: boolean;
}

const SCRIPT_STYLE_RE = /<(script|style|svg|NOSCRIPT|noscript)\b[^>]*>[\s\S]*?<\/\1>/gi;
const RAW_URL_ANCHOR_RE = /<a\b[^>]*>\s*https?:\/\/[\s\S]*?<\/a>/gi;
const HTML_TAG_RE = /<[^>]+>/g;
const PURE_HEX_RE = /^[0-9a-fA-F]+$/;
const PURE_DIGITS_RE = /^\d+$/;
const PURE_LOWER_RE = /^[a-z]+$/;
const PURE_UPPER_RE = /^[A-Z]+$/;
const STD_B64_RE = /^[A-Za-z0-9+/]{12,}={0,2}$/;
const URL_B64_RE = /^[A-Za-z0-9_-]{16,}={0,2}$/;
const HAS_DIGIT_RE = /\d/;
const HAS_LETTER_RE = /[A-Za-z]/;
const CJK_RE = /[\u3400-\u9fff\uf900-\ufaff]/;
const ASCII_WORD_OR_URL_CHAR_RE = /[A-Za-z0-9:/._?&=+#@%\-[\],;!'"() ]/;

function decodeBasicHtmlEntities(input: string): string {
  if (!input.includes("&")) return input;
  return input
    .replace(/&nbsp;/gi, " ")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&#x27;/gi, "'")
    .replace(/&#x2F;|&#47;/gi, "/")
    .replace(/&amp;/gi, "&");
}

function isAllowedDecodedCodePoint(cp: number): boolean {
  if (cp === 0x09 || cp === 0x0a || cp === 0x0d) return true;
  if (cp >= 0x20 && cp <= 0x7e) return true;
  if ((cp >= 0x00a1 && cp <= 0x00bf) || cp === 0x00d7 || cp === 0x00f7) return true;
  if (cp >= 0x2000 && cp <= 0x27ff) return true;
  if (cp >= 0x3000 && cp <= 0x303f) return true;
  if (cp >= 0x3400 && cp <= 0x9fff) return true;
  if (cp >= 0xac00 && cp <= 0xd7af) return true;
  if (cp >= 0xf900 && cp <= 0xfaff) return true;
  if (cp >= 0xff00 && cp <= 0xffef) return true;
  if (cp >= 0x1f300 && cp <= 0x1faff) return true;
  return false;
}

function isHumanReadableDecodedText(decoded: string, original: string): boolean {
  const trimmed = decoded.trim();
  if (!trimmed || trimmed === original) return false;
  const codePoints = Array.from(trimmed);
  if (codePoints.length < 2) return false;

  for (const ch of decoded) {
    const cp = ch.codePointAt(0);
    if (cp === undefined || !isAllowedDecodedCodePoint(cp)) {
      return false;
    }
  }

  const hasCjk = CJK_RE.test(trimmed);
  if (!hasCjk) {
    if (trimmed.length < 5) return false;
    let cleanChars = 0;
    let nonSpaceChars = 0;
    for (const ch of trimmed) {
      if (ch === " " || ch === "\t" || ch === "\n" || ch === "\r") continue;
      nonSpaceChars += 1;
      if (ASCII_WORD_OR_URL_CHAR_RE.test(ch)) {
        cleanChars += 1;
      }
    }
    if (nonSpaceChars === 0 || cleanChars / nonSpaceChars < 0.82) {
      return false;
    }
  }
  return true;
}

export function tryDecodeBase64Token(rawToken: string): string | null {
  const token = rawToken.trim();
  if (token.length < 12 || token.length > 2048) return null;
  const isStd = STD_B64_RE.test(token);
  const isUrlSafe = !isStd && URL_B64_RE.test(token);
  if (!isStd && !isUrlSafe) return null;

  const unpadded = token.replace(/=+$/, "");
  if (unpadded.length < 10) return null;
  if (
    PURE_DIGITS_RE.test(unpadded) ||
    PURE_LOWER_RE.test(unpadded) ||
    PURE_UPPER_RE.test(unpadded) ||
    PURE_HEX_RE.test(unpadded)
  ) {
    return null;
  }

  const hasPadding = token.endsWith("=");
  const hasPlusOrSlash = /[+/_-]/.test(unpadded);
  const hasMixedAlphaDigit = HAS_DIGIT_RE.test(unpadded) && HAS_LETTER_RE.test(unpadded);
  if (!hasPadding && !hasPlusOrSlash && !hasMixedAlphaDigit) {
    return null;
  }

  const rem = unpadded.length % 4;
  if (rem === 1) return null;
  if (!hasPadding && rem !== 0 && unpadded.length < 16) return null;

  const normalized =
    unpadded.replace(/-/g, "+").replace(/_/g, "/") +
    (rem === 0 ? "" : "=".repeat(4 - rem));

  try {
    let bytes: Uint8Array;
    if (typeof atob === "function") {
      const bin = atob(normalized);
      bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) {
        bytes[i] = bin.charCodeAt(i);
      }
    } else {
      return null;
    }
    const decoded = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    if (!isHumanReadableDecodedText(decoded, token)) {
      return null;
    }
    return decoded.trim();
  } catch {
    return null;
  }
}

function isTokenBoundaryBefore(text: string, startIdx: number): boolean {
  if (startIdx <= 0) return true;
  const prev = text[startIdx - 1];
  // Reject tokens attached to URL schemes/paths/queries/fragments or longer identifiers
  return !/[A-Za-z0-9+/_=:/.\-?&#%]/.test(prev);
}

function isTokenBoundaryAfter(text: string, endIdx: number): boolean {
  if (endIdx >= text.length) return true;
  const next = text[endIdx];
  return !/[A-Za-z0-9+/_=.-]/.test(next);
}

export function detectBase64SnippetsFromText(
  plainText: string,
  maxItems = 6
): DetectedBase64Snippet[] {
  if (!plainText || plainText.length < 12 || maxItems <= 0) return [];
  const results: DetectedBase64Snippet[] = [];
  const seen = new Set<string>();
  const candidateRe = /[A-Za-z0-9+/_-]{12,}={0,2}/g;
  let match: RegExpExecArray | null;
  while ((match = candidateRe.exec(plainText)) !== null) {
    const token = match[0];
    const start = match.index;
    const end = start + token.length;
    if (!isTokenBoundaryBefore(plainText, start) || !isTokenBoundaryAfter(plainText, end)) {
      continue;
    }
    if (seen.has(token)) continue;
    const decoded = tryDecodeBase64Token(token);
    if (!decoded) continue;
    seen.add(token);
    results.push({
      encoded: token,
      decoded,
      isUrl: /^https?:\/\/\S+$/i.test(decoded),
    });
    if (results.length >= maxItems) break;
  }
  return results;
}

export function detectBase64SnippetsFromHtml(
  rawHtml: string,
  maxItems = 6
): DetectedBase64Snippet[] {
  if (!rawHtml || rawHtml.length < 12 || maxItems <= 0) return [];
  const stripped = decodeBasicHtmlEntities(
    rawHtml
      .replace(SCRIPT_STYLE_RE, "\n")
      .replace(RAW_URL_ANCHOR_RE, "\n")
      .replace(HTML_TAG_RE, "\n")
  );
  return detectBase64SnippetsFromText(stripped, maxItems);
}
