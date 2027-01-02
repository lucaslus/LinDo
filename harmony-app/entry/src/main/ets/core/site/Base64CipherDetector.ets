// @contract
// Owned state:    stateless strict-ArkTS Base64 cipher detector & UTF-8 text decoder
// Inputs/Events:  Base64CipherDetector.detectFromPlainText, tryDecodeToken
// Forbidden:      network I/O, any/unknown types, false-positive matches on hex digests or URLs
// Log tag:        [harmony.site.base64]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

export class DetectedBase64Snippet {
  encoded: string;
  decoded: string;
  isUrl: boolean;

  constructor(encoded: string, decoded: string, isUrl: boolean) {
    this.encoded = encoded;
    this.decoded = decoded;
    this.isUrl = isUrl;
  }
}

const B64_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export class Base64CipherDetector {
  private static readonly STD_B64_RE: RegExp = /^[A-Za-z0-9+/]{12,}={0,2}$/;
  private static readonly URL_B64_RE: RegExp = /^[A-Za-z0-9_-]{16,}={0,2}$/;
  private static readonly PURE_HEX_RE: RegExp = /^[0-9a-fA-F]+$/;
  private static readonly PURE_DIGITS_RE: RegExp = /^\d+$/;
  private static readonly PURE_LOWER_RE: RegExp = /^[a-z]+$/;
  private static readonly PURE_UPPER_RE: RegExp = /^[A-Z]+$/;
  private static readonly HAS_DIGIT_RE: RegExp = /\d/;
  private static readonly HAS_LETTER_RE: RegExp = /[A-Za-z]/;
  private static readonly CJK_RE: RegExp = /[\u3400-\u9fff\uf900-\ufaff]/;
  private static readonly URL_PREFIX_RE: RegExp = /^https?:\/\/\S+$/i;

  private static isAllowedDecodedCodePoint(cp: number): boolean {
    if (cp === 0x09 || cp === 0x0A || cp === 0x0D) {
      return true;
    }
    if (cp >= 0x20 && cp <= 0x7E) {
      return true;
    }
    if ((cp >= 0x00A1 && cp <= 0x00BF) || cp === 0x00D7 || cp === 0x00F7) {
      return true;
    }
    if (cp >= 0x2000 && cp <= 0x27FF) {
      return true;
    }
    if (cp >= 0x3000 && cp <= 0x303F) {
      return true;
    }
    if (cp >= 0x3400 && cp <= 0x9FFF) {
      return true;
    }
    if (cp >= 0xAC00 && cp <= 0xD7AF) {
      return true;
    }
    if (cp >= 0xF900 && cp <= 0xFAFF) {
      return true;
    }
    if (cp >= 0xFF00 && cp <= 0xFFEF) {
      return true;
    }
    if (cp >= 0x1F300 && cp <= 0x1FAFF) {
      return true;
    }
    return false;
  }

  private static isAsciiWordOrUrlChar(code: number): boolean {
    if ((code >= 65 && code <= 90) || (code >= 97 && code <= 122) || (code >= 48 && code <= 57)) {
      return true;
    }
    const ch: string = String.fromCharCode(code);
    return ':/._?&=+#@%-[],;!\'"() '.indexOf(ch) >= 0;
  }

  private static decodeBase64Bytes(normalized: string): number[] | null {
    if (normalized.length === 0 || normalized.length % 4 !== 0) {
      return null;
    }
    const out: number[] = [];
    for (let i: number = 0; i < normalized.length; i += 4) {
      const c0: string = normalized.charAt(i);
      const c1: string = normalized.charAt(i + 1);
      const c2: string = normalized.charAt(i + 2);
      const c3: string = normalized.charAt(i + 3);
      const v0: number = B64_ALPHABET.indexOf(c0);
      const v1: number = B64_ALPHABET.indexOf(c1);
      if (v0 < 0 || v1 < 0) {
        return null;
      }
      const pad2: boolean = c2 === '=';
      const pad3: boolean = c3 === '=';
      if (pad2 && !pad3) {
        return null;
      }
      const v2: number = pad2 ? 0 : B64_ALPHABET.indexOf(c2);
      const v3: number = pad3 ? 0 : B64_ALPHABET.indexOf(c3);
      if (v2 < 0 || v3 < 0) {
        return null;
      }
      const triple: number = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;
      out.push((triple >> 16) & 0xFF);
      if (!pad2) {
        out.push((triple >> 8) & 0xFF);
      }
      if (!pad3) {
        out.push(triple & 0xFF);
      }
    }
    return out;
  }

  private static decodeUtf8Strict(bytes: number[]): string | null {
    let out: string = '';
    let i: number = 0;
    while (i < bytes.length) {
      const b0: number = bytes[i];
      if (b0 < 0x80) {
        out += String.fromCharCode(b0);
        i += 1;
      } else if ((b0 & 0xE0) === 0xC0) {
        if (i + 1 >= bytes.length) {
          return null;
        }
        const b1: number = bytes[i + 1];
        if ((b1 & 0xC0) !== 0x80) {
          return null;
        }
        const cp: number = ((b0 & 0x1F) << 6) | (b1 & 0x3F);
        if (cp < 0x80) {
          return null;
        }
        out += String.fromCharCode(cp);
        i += 2;
      } else if ((b0 & 0xF0) === 0xE0) {
        if (i + 2 >= bytes.length) {
          return null;
        }
        const b1: number = bytes[i + 1];
        const b2: number = bytes[i + 2];
        if ((b1 & 0xC0) !== 0x80 || (b2 & 0xC0) !== 0x80) {
          return null;
        }
        const cp: number = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F);
        if (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF)) {
          return null;
        }
        out += String.fromCharCode(cp);
        i += 3;
      } else if ((b0 & 0xF8) === 0xF0) {
        if (i + 3 >= bytes.length) {
          return null;
        }
        const b1: number = bytes[i + 1];
        const b2: number = bytes[i + 2];
        const b3: number = bytes[i + 3];
        if ((b1 & 0xC0) !== 0x80 || (b2 & 0xC0) !== 0x80 || (b3 & 0xC0) !== 0x80) {
          return null;
        }
        const cp: number = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F);
        if (cp < 0x10000 || cp > 0x10FFFF) {
          return null;
        }
        const adj: number = cp - 0x10000;
        out += String.fromCharCode(0xD800 + (adj >> 10), 0xDC00 + (adj & 0x3FF));
        i += 4;
      } else {
        return null;
      }
    }
    return out;
  }

  private static isHumanReadableDecodedText(decoded: string, original: string): boolean {
    const trimmed: string = decoded.trim();
    if (trimmed.length === 0 || trimmed === original) {
      return false;
    }
    let nonSpaceCount: number = 0;
    let idx: number = 0;
    while (idx < decoded.length) {
      const c1: number = decoded.charCodeAt(idx);
      let cp: number = c1;
      if (c1 >= 0xD800 && c1 <= 0xDBFF && idx + 1 < decoded.length) {
        const c2: number = decoded.charCodeAt(idx + 1);
        if (c2 >= 0xDC00 && c2 <= 0xDFFF) {
          cp = ((c1 - 0xD800) << 10) + (c2 - 0xDC00) + 0x10000;
          idx += 2;
        } else {
          idx += 1;
        }
      } else {
        idx += 1;
      }
      if (!Base64CipherDetector.isAllowedDecodedCodePoint(cp)) {
        return false;
      }
      if (cp !== 0x20 && cp !== 0x09 && cp !== 0x0A && cp !== 0x0D) {
        nonSpaceCount += 1;
      }
    }
    if (nonSpaceCount < 2) {
      return false;
    }

    const hasCjk: boolean = Base64CipherDetector.CJK_RE.test(trimmed);
    if (!hasCjk) {
      if (trimmed.length < 5) {
        return false;
      }
      let cleanChars: number = 0;
      let totalNonSpace: number = 0;
      for (let i: number = 0; i < trimmed.length; i++) {
        const code: number = trimmed.charCodeAt(i);
        if (code === 32 || code === 9 || code === 10 || code === 13) {
          continue;
        }
        totalNonSpace += 1;
        if (Base64CipherDetector.isAsciiWordOrUrlChar(code)) {
          cleanChars += 1;
        }
      }
      if (totalNonSpace === 0 || cleanChars / totalNonSpace < 0.82) {
        return false;
      }
    }
    return true;
  }

  static tryDecodeToken(rawToken: string): string | null {
    const token: string = rawToken.trim();
    if (token.length < 12 || token.length > 2048) {
      return null;
    }
    const isStd: boolean = Base64CipherDetector.STD_B64_RE.test(token);
    const isUrlSafe: boolean = !isStd && Base64CipherDetector.URL_B64_RE.test(token);
    if (!isStd && !isUrlSafe) {
      return null;
    }
    const unpadded: string = token.replace(/=+$/, '');
    if (unpadded.length < 10) {
      return null;
    }
    if (
      Base64CipherDetector.PURE_DIGITS_RE.test(unpadded) ||
      Base64CipherDetector.PURE_LOWER_RE.test(unpadded) ||
      Base64CipherDetector.PURE_UPPER_RE.test(unpadded) ||
      Base64CipherDetector.PURE_HEX_RE.test(unpadded)
    ) {
      return null;
    }

    const hasPadding: boolean = token.endsWith('=');
    const hasPlusOrSlash: boolean = /[+/_-]/.test(unpadded);
    const hasMixedAlphaDigit: boolean =
      Base64CipherDetector.HAS_DIGIT_RE.test(unpadded) &&
      Base64CipherDetector.HAS_LETTER_RE.test(unpadded);
    if (!hasPadding && !hasPlusOrSlash && !hasMixedAlphaDigit) {
      return null;
    }

    const rem: number = unpadded.length % 4;
    if (rem === 1) {
      return null;
    }
    if (!hasPadding && rem !== 0 && unpadded.length < 16) {
      return null;
    }

    const padTail: string = rem === 0 ? '' : (rem === 2 ? '==' : '=');
    const normalized: string = unpadded.replace(/-/g, '+').replace(/_/g, '/') + padTail;
    const bytes: number[] | null = Base64CipherDetector.decodeBase64Bytes(normalized);
    if (bytes === null) {
      return null;
    }
    const decoded: string | null = Base64CipherDetector.decodeUtf8Strict(bytes);
    if (decoded === null) {
      return null;
    }
    if (!Base64CipherDetector.isHumanReadableDecodedText(decoded, token)) {
      return null;
    }
    return decoded.trim();
  }

  private static isTokenBoundaryBefore(text: string, startIdx: number): boolean {
    if (startIdx <= 0) {
      return true;
    }
    const prev: string = text.charAt(startIdx - 1);
    return !/[A-Za-z0-9+/_=:/.\-?&#%]/.test(prev);
  }

  private static isTokenBoundaryAfter(text: string, endIdx: number): boolean {
    if (endIdx >= text.length) {
      return true;
    }
    const next: string = text.charAt(endIdx);
    return !/[A-Za-z0-9+/_=.-]/.test(next);
  }

  static detectFromPlainText(plainText: string, maxItems: number = 6): DetectedBase64Snippet[] {
    if (plainText.length < 12 || maxItems <= 0) {
      return [];
    }
    const results: DetectedBase64Snippet[] = [];
    const seen: Set<string> = new Set<string>();
    const scanRe: RegExp = /[A-Za-z0-9+/_-]{12,}={0,2}/g;
    let match: RegExpExecArray | null = scanRe.exec(plainText);
    while (match !== null) {
      const token: string = match[0];
      const start: number = match.index;
      const end: number = start + token.length;
      if (
        Base64CipherDetector.isTokenBoundaryBefore(plainText, start) &&
        Base64CipherDetector.isTokenBoundaryAfter(plainText, end) &&
        !seen.has(token)
      ) {
        const decoded: string | null = Base64CipherDetector.tryDecodeToken(token);
        if (decoded !== null) {
          seen.add(token);
          results.push(
            new DetectedBase64Snippet(
              token,
              decoded,
              Base64CipherDetector.URL_PREFIX_RE.test(decoded)
            )
          );
          if (results.length >= maxItems) {
            break;
          }
        }
      }
      match = scanRe.exec(plainText);
    }
    return results;
  }
}
