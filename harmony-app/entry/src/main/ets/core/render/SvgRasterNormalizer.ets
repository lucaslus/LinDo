/**
 * 纯无 I/O 的 SVG 载荷探测与离屏光栅化尺寸归一化模块：
 * - 仅解析并改写头部 `<svg ...>` 开标签（<= 32 KB），正文 `<path>` 字节通过 `Uint8Array.set` 零拷贝拼接，
 *   避免对 1 MB+ 照片转矢量 SVG 分配整段大字符串；
 * - 补齐 HarmonyOS `@kit.ImageKit` 必需的根 `<svg width="..." height="...">` 像素尺寸，
 *   并在原图缺少 `viewBox` 时注入 `viewBox="0 0 W H"` 防止按目标分辨率放大时裁切；
 * - 识别 `<style>` / `<foreignObject>` / `<filter>` / `currentColor` / `var(--`，自动路由到 ArkWeb Chromium 画布光栅化。
 */

export const MAX_RAW_SVG_FALLBACK_BYTES: number = 48 * 1024;
export const DEFAULT_SVG_RASTER_DENSITY: number = 3;
export const DEFAULT_SVG_RASTER_MAX_SIDE_PX: number = 1440;
export const DEFAULT_SVG_RASTER_MAX_PIXELS: number = 1_800_000;

export class NormalizedSvgRasterPlan {
  readonly intrinsicWidthCssPx: number;
  readonly intrinsicHeightCssPx: number;
  readonly targetWidthPx: number;
  readonly targetHeightPx: number;
  readonly normalizedSvgBytes: Uint8Array;
  readonly prefersBrowserEngine: boolean;

  constructor(
    intrinsicWidthCssPx: number,
    intrinsicHeightCssPx: number,
    targetWidthPx: number,
    targetHeightPx: number,
    normalizedSvgBytes: Uint8Array,
    prefersBrowserEngine: boolean
  ) {
    this.intrinsicWidthCssPx = intrinsicWidthCssPx;
    this.intrinsicHeightCssPx = intrinsicHeightCssPx;
    this.targetWidthPx = targetWidthPx;
    this.targetHeightPx = targetHeightPx;
    this.normalizedSvgBytes = normalizedSvgBytes;
    this.prefersBrowserEngine = prefersBrowserEngine;
  }
}

class SvgOpenTagSpan {
  readonly start: number;
  readonly end: number;

  constructor(start: number, end: number) {
    this.start = start;
    this.end = end;
  }
}

class SvgViewBoxSpec {
  readonly minX: number;
  readonly minY: number;
  readonly width: number;
  readonly height: number;

  constructor(minX: number, minY: number, width: number, height: number) {
    this.minX = minX;
    this.minY = minY;
    this.width = width;
    this.height = height;
  }
}

function isAsciiWhitespace(b: number): boolean {
  return b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;
}

function toAsciiLower(b: number): number {
  return b >= 0x41 && b <= 0x5a ? (b + 32) : b;
}

function matchesAsciiLowerAt(bytes: Uint8Array, offset: number, limit: number, lowerAscii: string): boolean {
  const n: number = lowerAscii.length;
  if (offset < 0 || offset + n > limit) {
    return false;
  }
  for (let i = 0; i < n; i++) {
    if (toAsciiLower(bytes[offset + i]) !== lowerAscii.charCodeAt(i)) {
      return false;
    }
  }
  return true;
}

function findSequence(bytes: Uint8Array, start: number, limit: number, needle: string): number {
  const n: number = needle.length;
  const maxStart: number = limit - n;
  for (let i = start; i <= maxStart; i++) {
    let matched: boolean = true;
    for (let j = 0; j < n; j++) {
      if (bytes[i + j] !== needle.charCodeAt(j)) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return i;
    }
  }
  return -1;
}

function skipDoctypeDeclaration(bytes: Uint8Array, start: number, limit: number): number {
  // Expected prefix: `<!doctype`
  let p: number = start + 9;
  while (p < limit && isAsciiWhitespace(bytes[p])) {
    p += 1;
  }
  // Reject non-SVG doctypes (e.g. `<!DOCTYPE html>`)
  if (!matchesAsciiLowerAt(bytes, p, limit, 'svg')) {
    return -1;
  }
  const afterName: number = p + 3;
  if (afterName < limit) {
    const ch: number = bytes[afterName];
    if (!isAsciiWhitespace(ch) && ch !== 0x3e && ch !== 0x5b) { // whitespace, '>', '['
      return -1;
    }
  }
  let bracketDepth: number = 0;
  let quote: number = 0;
  while (p < limit) {
    const b: number = bytes[p];
    if (quote !== 0) {
      if (b === quote) {
        quote = 0;
      }
    } else if (b === 0x22 || b === 0x27) {
      quote = b;
    } else if (b === 0x5b) { // '['
      bracketDepth += 1;
    } else if (b === 0x5d) { // ']'
      if (bracketDepth > 0) {
        bracketDepth -= 1;
      }
    } else if (b === 0x3e && bracketDepth === 0) { // '>'
      return p + 1;
    }
    p += 1;
  }
  return -1;
}

function locateSvgOpenTagSpan(bytes: Uint8Array, maxScanBytes: number): SvgOpenTagSpan | null {
  const limit: number = Math.min(bytes.length, maxScanBytes);
  if (limit < 4) {
    return null;
  }
  // Reject UTF-16 BOMs
  if ((bytes[0] === 0xfe && bytes[1] === 0xff) || (bytes[0] === 0xff && bytes[1] === 0xfe)) {
    return null;
  }
  let pos: number = 0;
  // Skip UTF-8 BOM
  if (limit >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
    pos = 3;
  }
  let guard: number = 0;
  while (pos < limit && guard < 64) {
    guard += 1;
    while (pos < limit && isAsciiWhitespace(bytes[pos])) {
      pos += 1;
    }
    if (pos + 4 <= limit && bytes[pos] === 0x3c && bytes[pos + 1] === 0x21 &&
      bytes[pos + 2] === 0x2d && bytes[pos + 3] === 0x2d) {
      // XML comment <!-- ... -->
      const endIdx: number = findSequence(bytes, pos + 4, limit, '-->');
      if (endIdx < 0) {
        return null;
      }
      pos = endIdx + 3;
      continue;
    }
    if (pos + 2 <= limit && bytes[pos] === 0x3c && bytes[pos + 1] === 0x3f) {
      // Processing instruction <? ... ?>
      const endIdx: number = findSequence(bytes, pos + 2, limit, '?>');
      if (endIdx < 0) {
        return null;
      }
      pos = endIdx + 2;
      continue;
    }
    if (matchesAsciiLowerAt(bytes, pos, limit, '<!doctype')) {
      const nextPos: number = skipDoctypeDeclaration(bytes, pos, limit);
      if (nextPos < 0) {
        return null;
      }
      pos = nextPos;
      continue;
    }
    break;
  }
  if (!matchesAsciiLowerAt(bytes, pos, limit, '<svg')) {
    return null;
  }
  const afterTag: number = pos + 4;
  if (afterTag >= limit) {
    return null;
  }
  const delim: number = bytes[afterTag];
  if (!isAsciiWhitespace(delim) && delim !== 0x3e && delim !== 0x2f) {
    return null;
  }
  let quote: number = 0;
  for (let i = afterTag; i < limit; i++) {
    const b: number = bytes[i];
    if (quote !== 0) {
      if (b === quote) {
        quote = 0;
      }
    } else if (b === 0x22 || b === 0x27) {
      quote = b;
    } else if (b === 0x3e) { // '>'
      return new SvgOpenTagSpan(pos, i + 1);
    }
  }
  return null;
}

export function isSvgPayloadBytes(bytes: Uint8Array): boolean {
  if (bytes.length < 4) {
    return false;
  }
  return locateSvgOpenTagSpan(bytes, 8192) !== null;
}

export function parseSvgCssLengthPx(raw: string): number {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0 || trimmed.endsWith('%')) {
    return 0;
  }
  const m: RegExpExecArray | null =
    /^([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)\s*(px|pt|pc|in|cm|mm|em|rem)?$/i.exec(trimmed);
  if (m === null) {
    return 0;
  }
  const num: number = Number(m[1] ?? '');
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  const unit: string = (m[2] ?? '').toLowerCase();
  let factor: number = 1;
  if (unit === 'pt') {
    factor = 96 / 72;
  } else if (unit === 'pc') {
    factor = 16;
  } else if (unit === 'in') {
    factor = 96;
  } else if (unit === 'cm') {
    factor = 96 / 2.54;
  } else if (unit === 'mm') {
    factor = 96 / 25.4;
  } else if (unit === 'em' || unit === 'rem') {
    factor = 16;
  }
  const px: number = num * factor;
  if (!Number.isFinite(px) || px <= 0 || px > 32768) {
    return 0;
  }
  return px;
}

function readStandaloneTagAttr(openTag: string, attrName: string): string {
  const re: RegExp = new RegExp('(?:^|[\\s])' + attrName + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s/>]+))', 'i');
  const m: RegExpExecArray | null = re.exec(openTag);
  if (m === null) {
    return '';
  }
  if (m[1] !== undefined) {
    return m[1].trim();
  }
  if (m[2] !== undefined) {
    return m[2].trim();
  }
  return (m[3] ?? '').trim();
}

function parseSvgViewBox(raw: string): SvgViewBoxSpec | null {
  const clean: string = raw.trim();
  if (clean.length === 0) {
    return null;
  }
  const parts: string[] = clean.split(/[\s,]+/).filter((s: string) => s.length > 0);
  if (parts.length !== 4) {
    return null;
  }
  const minX: number = Number(parts[0]);
  const minY: number = Number(parts[1]);
  const w: number = Number(parts[2]);
  const h: number = Number(parts[3]);
  if (!Number.isFinite(minX) || !Number.isFinite(minY) || !Number.isFinite(w) || !Number.isFinite(h)) {
    return null;
  }
  if (w <= 0 || h <= 0) {
    return null;
  }
  return new SvgViewBoxSpec(minX, minY, w, h);
}

function decodeUtf8Slice(bytes: Uint8Array, start: number, end: number): string {
  let out: string = '';
  let i: number = start;
  while (i < end) {
    const b0: number = bytes[i];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
      i += 1;
    } else if ((b0 & 0xe0) === 0xc0 && i + 1 < end) {
      const cp: number = ((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f);
      out += String.fromCharCode(cp);
      i += 2;
    } else if ((b0 & 0xf0) === 0xe0 && i + 2 < end) {
      const cp: number = ((b0 & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f);
      out += String.fromCharCode(cp);
      i += 3;
    } else if ((b0 & 0xf8) === 0xf0 && i + 3 < end) {
      let cp: number = ((b0 & 0x07) << 18) | ((bytes[i + 1] & 0x3f) << 12) |
        ((bytes[i + 2] & 0x3f) << 6) | (bytes[i + 3] & 0x3f);
      cp -= 0x10000;
      out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
      i += 4;
    } else {
      out += '\uFFFD';
      i += 1;
    }
  }
  return out;
}

function encodeUtf8String(text: string): Uint8Array {
  const tmp: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        cp = 0x10000 + (((cp - 0xd800) << 10) | (low - 0xdc00));
        i += 1;
      }
    }
    if (cp < 0x80) {
      tmp.push(cp);
    } else if (cp < 0x800) {
      tmp.push(0xc0 | (cp >> 6), 0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      tmp.push(0xe0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f));
    } else {
      tmp.push(
        0xf0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3f),
        0x80 | ((cp >> 6) & 0x3f),
        0x80 | (cp & 0x3f)
      );
    }
  }
  const out: Uint8Array = new Uint8Array(tmp.length);
  for (let i = 0; i < tmp.length; i++) {
    out[i] = tmp[i];
  }
  return out;
}

function detectBrowserSvgEngineNeeded(bytes: Uint8Array): boolean {
  const len: number = bytes.length;
  for (let i = 0; i < len; i++) {
    const b: number = bytes[i];
    if (b === 0x3c) { // '<'
      if (matchesAsciiLowerAt(bytes, i + 1, len, 'style')) {
        const after: number = i + 6;
        if (after < len && (isAsciiWhitespace(bytes[after]) || bytes[after] === 0x3e)) {
          return true;
        }
      } else if (matchesAsciiLowerAt(bytes, i + 1, len, 'foreignobject')) {
        const after: number = i + 14;
        if (after < len && (isAsciiWhitespace(bytes[after]) || bytes[after] === 0x3e || bytes[after] === 0x2f)) {
          return true;
        }
      } else if (matchesAsciiLowerAt(bytes, i + 1, len, 'filter')) {
        const after: number = i + 7;
        if (after < len && (isAsciiWhitespace(bytes[after]) || bytes[after] === 0x3e || bytes[after] === 0x2f)) {
          return true;
        }
      }
    } else if (b === 0x63 || b === 0x43) { // 'c' or 'C' -> currentColor
      if (matchesAsciiLowerAt(bytes, i, len, 'currentcolor')) {
        return true;
      }
    } else if (b === 0x76 || b === 0x56) { // 'v' or 'V' -> var(--
      if (matchesAsciiLowerAt(bytes, i, len, 'var(--')) {
        return true;
      }
    }
  }
  return false;
}

function formatViewBoxCoord(val: number): string {
  const rounded: number = Math.round(val * 100) / 100;
  return rounded.toString();
}

export function buildSvgRasterPlanFromBytes(
  bytes: Uint8Array,
  densityScale: number = DEFAULT_SVG_RASTER_DENSITY,
  maxSidePx: number = DEFAULT_SVG_RASTER_MAX_SIDE_PX,
  maxTotalPixels: number = DEFAULT_SVG_RASTER_MAX_PIXELS
): NormalizedSvgRasterPlan | null {
  const span: SvgOpenTagSpan | null = locateSvgOpenTagSpan(bytes, 32768);
  if (span === null) {
    return null;
  }
  const openTag: string = decodeUtf8Slice(bytes, span.start, span.end);
  const rawWidth: string = readStandaloneTagAttr(openTag, 'width');
  const rawHeight: string = readStandaloneTagAttr(openTag, 'height');
  const rawViewBox: string = readStandaloneTagAttr(openTag, 'viewBox');
  const vb: SvgViewBoxSpec | null = parseSvgViewBox(rawViewBox);
  const parsedW: number = parseSvgCssLengthPx(rawWidth);
  const parsedH: number = parseSvgCssLengthPx(rawHeight);

  let intrinsicW: number = 512;
  let intrinsicH: number = 512;
  if (parsedW > 0 && parsedH > 0) {
    intrinsicW = parsedW;
    intrinsicH = parsedH;
  } else if (parsedW > 0 && vb !== null) {
    intrinsicW = parsedW;
    intrinsicH = parsedW * (vb.height / vb.width);
  } else if (parsedH > 0 && vb !== null) {
    intrinsicH = parsedH;
    intrinsicW = parsedH * (vb.width / vb.height);
  } else if (vb !== null) {
    intrinsicW = vb.width;
    intrinsicH = vb.height;
  }

  const safeDensity: number = Math.max(1, densityScale);
  const safeMaxSide: number = Math.max(64, maxSidePx);
  const safeMaxPixels: number = Math.max(4096, maxTotalPixels);

  let desiredW: number = intrinsicW * safeDensity;
  let desiredH: number = intrinsicH * safeDensity;
  const longest: number = Math.max(desiredW, desiredH);
  if (longest > safeMaxSide) {
    const scale: number = safeMaxSide / longest;
    desiredW *= scale;
    desiredH *= scale;
  }
  const area: number = desiredW * desiredH;
  if (area > safeMaxPixels) {
    const areaScale: number = Math.sqrt(safeMaxPixels / area);
    desiredW *= areaScale;
    desiredH *= areaScale;
  }
  const targetW: number = Math.max(1, Math.round(desiredW));
  const targetH: number = Math.max(1, Math.round(desiredH));

  const isSelfClosing: boolean = openTag.endsWith('/>');
  const closeSuffix: string = isSelfClosing ? '/>' : '>';
  let innerOpen: string = openTag.slice(0, openTag.length - closeSuffix.length);
  innerOpen = innerOpen.replace(/(^|[\s])(?:width|height)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s/>]+)/gi, '$1');
  let injected: string = ' width="' + targetW.toString() + '" height="' + targetH.toString() + '"';
  if (vb === null) {
    injected += ' viewBox="0 0 ' + formatViewBoxCoord(intrinsicW) + ' ' + formatViewBoxCoord(intrinsicH) + '"';
  }
  const rewrittenOpenTag: string = innerOpen.trimEnd() + injected + closeSuffix;
  const rewrittenBytes: Uint8Array = encodeUtf8String(rewrittenOpenTag);

  const tailLen: number = bytes.length - span.end;
  const out: Uint8Array = new Uint8Array(span.start + rewrittenBytes.length + tailLen);
  if (span.start > 0) {
    out.set(bytes.subarray(0, span.start), 0);
  }
  out.set(rewrittenBytes, span.start);
  if (tailLen > 0) {
    out.set(bytes.subarray(span.end), span.start + rewrittenBytes.length);
  }

  const prefersBrowserEngine: boolean = detectBrowserSvgEngineNeeded(bytes);
  return new NormalizedSvgRasterPlan(
    intrinsicW,
    intrinsicH,
    targetW,
    targetH,
    out,
    prefersBrowserEngine
  );
}
