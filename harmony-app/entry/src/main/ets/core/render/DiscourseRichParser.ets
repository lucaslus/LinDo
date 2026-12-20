import { decodeHtmlEntities, stripHtmlToPlainText } from '../model/LinuxDoModels';
import { LinuxDoEmojiCatalog } from '../site/LinuxDoEmojiCatalog';
import { ForumSpecialEmbedSpec, LinuxDoSiteRules } from '../site/LinuxDoSiteRules';
import { normalizeAbsoluteLinuxDoUrl } from '../theme/LinDoPalette';

export type RichInlineSpanKind =
  | 'text'
  | 'bold'
  | 'italic'
  | 'strike'
  | 'underline'
  | 'code'
  | 'link'
  | 'mention'
  | 'footnote'
  | 'emoji'
  | 'spoiler'
  | 'image';

export class RichInlineSpan {
  kind: RichInlineSpanKind = 'text';
  text: string = '';
  url: string = '';
  bold: boolean = false;
  italic: boolean = false;
  strike: boolean = false;
  underline: boolean = false;
  code: boolean = false;
  largeEmoji: boolean = false;
  colorHex: string = '';
  bgColorHex: string = '';
  headingLevel: number = 0;
  mutedSecondary: boolean = false;
  imageAlt: string = '';
  imageFullUrl: string = '';
  imageWidth: number = 0;
  imageHeight: number = 0;
  linkUrl: string = '';

  constructor(
    kind: RichInlineSpanKind,
    text: string,
    url: string = ''
  ) {
    this.kind = kind;
    this.text = text;
    this.url = url;
    this.bold = kind === 'bold';
    this.italic = kind === 'italic';
    this.strike = kind === 'strike';
    this.underline = kind === 'underline';
    this.code = kind === 'code';
  }
}

export class RichImageItem {
  url: string = '';
  fullUrl: string = '';
  linkUrl: string = '';
  alt: string = '';
  width: number = 0;
  height: number = 0;
  aspectRatio: number = 0;

  constructor(
    url: string,
    alt: string = '',
    width: number = 0,
    height: number = 0,
    fullUrl: string = '',
    linkUrl: string = ''
  ) {
    this.url = url;
    this.fullUrl = fullUrl.length > 0 ? fullUrl : url;
    this.linkUrl = linkUrl;
    this.alt = alt;
    this.width = width;
    this.height = height;
    if (width >= 48 && height >= 48) {
      this.aspectRatio = Math.max(0.25, Math.min(6.0, width / height));
    }
  }

  resolvedFullUrl(): string {
    return this.fullUrl.trim().length > 0 ? this.fullUrl : this.url;
  }
}

export type RichBlockKind =
  | 'heading'
  | 'paragraph'
  | 'list'
  | 'code'
  | 'math'
  | 'quote'
  | 'callout'
  | 'details'
  | 'spoiler_block'
  | 'table'
  | 'poll'
  | 'onebox'
  | 'media'
  | 'image_gallery'
  | 'divider';

export class RichBlockNode {
  kind: RichBlockKind = 'paragraph';
  level: number = 2;
  ordered: boolean = false;
  listStart: number = 1;
  listItems: Array<RichInlineSpan[]> = [];
  spans: RichInlineSpan[] = [];
  text: string = '';
  lang: string = '';
  quoteUser: string = '';
  quotePostNumber: number = 0;
  quoteTopicId: number = 0;
  quoteAvatar: string = '';
  quoteTitle: string = '';
  quoteTitleUrl: string = '';
  quoteIsFull: boolean = true;
  calloutKind: string = 'NOTE';
  calloutTitle: string = '';
  calloutCollapsible: boolean = false;
  calloutDefaultExpanded: boolean = true;
  summaryTitle: string = '';
  innerBlocks: RichBlockNode[] = [];
  tableHeaders: string[] = [];
  tableRows: string[][] = [];
  tableHeaderRich: Array<RichInlineSpan[]> = [];
  tableRowsRich: Array<Array<RichInlineSpan[]>> = [];
  oneboxDomain: string = '';
  oneboxTitle: string = '';
  oneboxDesc: string = '';
  oneboxUrl: string = '';
  oneboxImageUrl: string = '';
  pollName: string = 'poll';
  pollTitle: string = '';
  pollMultiple: boolean = false;
  pollMin: number = 1;
  pollMax: number = 1;
  pollClosed: boolean = false;
  pollFallbackOptions: string[] = [];
  mediaKind: 'audio' | 'video' | 'iframe' = 'video';
  mediaUrl: string = '';
  mediaPosterUrl: string = '';
  mediaLabel: string = '';
  mediaMimeType: string = '';
  images: RichImageItem[] = [];
}

class InlineStyleState {
  bold: boolean = false;
  italic: boolean = false;
  strike: boolean = false;
  underline: boolean = false;
  code: boolean = false;
  href: string = '';
  isMention: boolean = false;
  isFootnote: boolean = false;
  isHashtag: boolean = false;
  isLightbox: boolean = false;
  colorHex: string = '';
  bgColorHex: string = '';

  clone(): InlineStyleState {
    const c: InlineStyleState = new InlineStyleState();
    c.bold = this.bold;
    c.italic = this.italic;
    c.strike = this.strike;
    c.underline = this.underline;
    c.code = this.code;
    c.href = this.href;
    c.isMention = this.isMention;
    c.isFootnote = this.isFootnote;
    c.isHashtag = this.isHashtag;
    c.isLightbox = this.isLightbox;
    c.colorHex = this.colorHex;
    c.bgColorHex = this.bgColorHex;
    return c;
  }
}

class BalancedBlockMatch {
  tagName: string;
  openTag: string;
  innerHtml: string;
  fullHtml: string;
  startIndex: number;
  endIndex: number;

  constructor(
    tagName: string,
    openTag: string,
    innerHtml: string,
    fullHtml: string,
    startIndex: number,
    endIndex: number
  ) {
    this.tagName = tagName;
    this.openTag = openTag;
    this.innerHtml = innerHtml;
    this.fullHtml = fullHtml;
    this.startIndex = startIndex;
    this.endIndex = endIndex;
  }
}

const MAX_PARSE_DEPTH: number = 32;

const IMAGE_FILE_EXTENSIONS: string[] = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.avif', '.svg'];

const NAMED_CSS_COLORS: Map<string, string> = new Map<string, string>([
  ['red', '#EF4444'], ['crimson', '#DC2626'], ['darkred', '#991B1B'], ['tomato', '#F97316'],
  ['orange', '#F97316'], ['darkorange', '#EA580C'], ['amber', '#F59E0B'], ['gold', '#EAB308'],
  ['yellow', '#EAB308'], ['green', '#22C55E'], ['darkgreen', '#15803D'], ['lime', '#84CC16'],
  ['emerald', '#10B981'], ['teal', '#14B8A6'], ['cyan', '#06B6D4'], ['aqua', '#06B6D4'],
  ['skyblue', '#38BDF8'], ['blue', '#3B82F6'], ['royalblue', '#2563EB'], ['navy', '#1E40AF'],
  ['indigo', '#6366F1'], ['purple', '#A855F7'], ['violet', '#8B5CF6'], ['magenta', '#D946EF'],
  ['fuchsia', '#D946EF'], ['pink', '#EC4899'], ['hotpink', '#EC4899'], ['brown', '#A16207'],
  ['gray', '#9CA3AF'], ['grey', '#9CA3AF'], ['silver', '#CBD5E1'], ['white', '#F8FAFC'],
  ['black', '#111827']
]);

function readAttr(tagHtml: string, attrName: string): string {
  const dq: RegExp = new RegExp('\\b' + attrName + '\\s*=\\s*"([^"]*)"', 'i');
  const m1: RegExpExecArray | null = dq.exec(tagHtml);
  if (m1 !== null) {
    return decodeHtmlEntities(m1[1] ?? '');
  }
  const sq: RegExp = new RegExp('\\b' + attrName + "\\s*=\\s*'([^']*)'", 'i');
  const m2: RegExpExecArray | null = sq.exec(tagHtml);
  if (m2 !== null) {
    return decodeHtmlEntities(m2[1] ?? '');
  }
  return '';
}

function hasClassToken(tagHtml: string, token: string): boolean {
  const cls: string = readAttr(tagHtml, 'class').toLowerCase();
  if (cls.length === 0) {
    return false;
  }
  const parts: string[] = cls.split(/\s+/);
  const needle: string = token.toLowerCase();
  for (let i = 0; i < parts.length; i++) {
    if (parts[i] === needle) {
      return true;
    }
  }
  return false;
}

function hasClassSubstring(tagHtml: string, substr: string): boolean {
  return readAttr(tagHtml, 'class').toLowerCase().includes(substr.toLowerCase());
}

function parsePositiveImgDim(raw: string): number {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0 || trimmed.endsWith('%')) {
    return 0;
  }
  const clean: string = trimmed.replace(/px$/i, '').trim();
  const n: number = Number(clean);
  if (!Number.isFinite(n)) {
    return 0;
  }
  const rounded: number = Math.round(n);
  return rounded >= 1 && rounded <= 20000 ? rounded : 0;
}

function parseIntAttr(tagHtml: string, attrName: string): number {
  return parsePositiveImgDim(readAttr(tagHtml, attrName));
}

function isImageAssetUrl(rawUrl: string): boolean {
  const cleanPath: string = rawUrl.split('#')[0].split('?')[0].toLowerCase();
  if (cleanPath.includes('/uploads/') || rawUrl.toLowerCase().includes('.ldstatic.com')) {
    return true;
  }
  for (let i = 0; i < IMAGE_FILE_EXTENSIONS.length; i++) {
    if (cleanPath.endsWith(IMAGE_FILE_EXTENSIONS[i])) {
      return true;
    }
  }
  return false;
}

export function sanitizeSafeCssColor(raw: string): string {
  const clean: string = raw.trim().replace(/!important$/i, '').trim();
  if (clean.length === 0 || clean.length > 48) {
    return '';
  }
  const lower: string = clean.toLowerCase();
  if (lower.includes('url(') || lower.includes('expression(') || lower.includes('javascript:') || lower.includes(';')) {
    return '';
  }
  const named: string | undefined = NAMED_CSS_COLORS.get(lower);
  if (named !== undefined) {
    return named;
  }
  if (/^#([0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(clean)) {
    const upper: string = clean.toUpperCase();
    if (upper.length === 4) {
      const r: string = upper.charAt(1);
      const g: string = upper.charAt(2);
      const b: string = upper.charAt(3);
      return '#' + r + r + g + g + b + b;
    }
    if (upper.length === 5) {
      // CSS #RGBA -> ArkUI #AARRGGBB
      const r: string = upper.charAt(1);
      const g: string = upper.charAt(2);
      const b: string = upper.charAt(3);
      const a: string = upper.charAt(4);
      return '#' + a + a + r + r + g + g + b + b;
    }
    if (upper.length === 9) {
      // CSS #RRGGBBAA -> ArkUI #AARRGGBB
      return '#' + upper.slice(7, 9) + upper.slice(1, 7);
    }
    return upper;
  }
  const rgbM: RegExpExecArray | null = /^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([0-9.]+))?\s*\)$/i.exec(clean);
  if (rgbM !== null) {
    const r: number = Math.max(0, Math.min(255, Number(rgbM[1] ?? '0') || 0));
    const g: number = Math.max(0, Math.min(255, Number(rgbM[2] ?? '0') || 0));
    const b: number = Math.max(0, Math.min(255, Number(rgbM[3] ?? '0') || 0));
    const toHex2 = (v: number): string => v.toString(16).padStart(2, '0').toUpperCase();
    const aStr: string = (rgbM[4] ?? '').trim();
    if (aStr.length > 0) {
      const aNum: number = Number(aStr);
      const aByte: number = Math.max(0, Math.min(255, Math.round((Number.isFinite(aNum) ? aNum : 1) * 255)));
      return '#' + toHex2(aByte) + toHex2(r) + toHex2(g) + toHex2(b);
    }
    return '#' + toHex2(r) + toHex2(g) + toHex2(b);
  }
  return '';
}

function extractInlineColors(tagHtml: string, tagName: string): string[] {
  let fg: string = sanitizeSafeCssColor(
    readAttr(tagHtml, 'data-color') || (tagName === 'font' ? readAttr(tagHtml, 'color') : '')
  );
  let bg: string = sanitizeSafeCssColor(readAttr(tagHtml, 'data-bgcolor'));
  const styleAttr: string = readAttr(tagHtml, 'style');
  if (styleAttr.length > 0) {
    const decls: string[] = styleAttr.split(';');
    for (let i = 0; i < decls.length; i++) {
      const decl: string = decls[i];
      const colonIdx: number = decl.indexOf(':');
      if (colonIdx > 0) {
        const prop: string = decl.slice(0, colonIdx).trim().toLowerCase();
        const val: string = decl.slice(colonIdx + 1).trim();
        if (prop === 'color' && fg.length === 0) {
          fg = sanitizeSafeCssColor(val);
        } else if ((prop === 'background-color' || prop === 'background') && bg.length === 0) {
          bg = sanitizeSafeCssColor(val);
        }
      }
    }
  }
  return [fg, bg];
}

function resolveLinkUrlPreservingSpecial(rawHref: string): string {
  const clean: string = rawHref.trim();
  if (clean.length === 0) {
    return '';
  }
  if (clean.startsWith('#') && clean.length > 1) {
    return clean;
  }
  if (clean.toLowerCase().startsWith('mailto:')) {
    return clean;
  }
  if (clean.toLowerCase().startsWith('javascript:') || clean.toLowerCase().startsWith('vbscript:')) {
    return '';
  }
  return normalizeAbsoluteLinuxDoUrl(clean);
}

function isEmojiImgTag(tagHtml: string): boolean {
  const cls: string = readAttr(tagHtml, 'class').toLowerCase();
  const src: string = (readAttr(tagHtml, 'src') || readAttr(tagHtml, 'data-src')).toLowerCase();
  return /\bemoji\b/i.test(cls) || src.includes('/images/emoji/') || src.includes('/emoji/') || src.includes('twemoji');
}

function findMatchingCloseTag(html: string, tagName: string, openTagStart: number, openTagEnd: number): BalancedBlockMatch {
  const lowerTag: string = tagName.toLowerCase();
  const tagRe: RegExp = new RegExp('<(\\/?)' + lowerTag + '\\b[^>]*>', 'gi');
  tagRe.lastIndex = openTagEnd;
  let depth: number = 1;
  let m: RegExpExecArray | null = tagRe.exec(html);
  while (m !== null) {
    const tok: string = m[0];
    const isClose: boolean = (m[1] ?? '') === '/';
    const isSelfClose: boolean = !isClose && tok.endsWith('/>');
    if (!isSelfClose) {
      depth += isClose ? -1 : 1;
      if (depth === 0) {
        const endIdx: number = m.index + tok.length;
        return new BalancedBlockMatch(
          lowerTag,
          html.slice(openTagStart, openTagEnd),
          html.slice(openTagEnd, m.index),
          html.slice(openTagStart, endIdx),
          openTagStart,
          endIdx
        );
      }
    }
    if (tagRe.lastIndex === m.index) {
      tagRe.lastIndex += 1;
    }
    m = tagRe.exec(html);
  }
  return new BalancedBlockMatch(
    lowerTag,
    html.slice(openTagStart, openTagEnd),
    html.slice(openTagEnd),
    html.slice(openTagStart),
    openTagStart,
    html.length
  );
}

function pushStyledSpan(out: RichInlineSpan[], rawText: string, style: InlineStyleState): void {
  if (rawText.length === 0) {
    return;
  }
  const normalizedText: string = style.code ? rawText : rawText.replace(/[\t\r\n ]+/g, ' ');
  if (normalizedText.length === 0) {
    return;
  }
  let kind: RichInlineSpanKind = 'text';
  if (style.isFootnote) {
    kind = 'footnote';
  } else if (style.isMention) {
    kind = 'mention';
  } else if (style.href.length > 0) {
    kind = 'link';
  } else if (style.code) {
    kind = 'code';
  } else if (style.strike) {
    kind = 'strike';
  } else if (style.bold) {
    kind = 'bold';
  } else if (style.italic) {
    kind = 'italic';
  } else if (style.underline) {
    kind = 'underline';
  }
  const sp: RichInlineSpan = new RichInlineSpan(kind, normalizedText, style.href);
  sp.bold = style.bold;
  sp.italic = style.italic;
  sp.strike = style.strike;
  sp.underline = style.underline;
  sp.code = style.code;
  sp.colorHex = style.colorHex;
  sp.bgColorHex = style.bgColorHex;
  out.push(sp);
}

function pushStyledTextWithEmojis(out: RichInlineSpan[], rawText: string, style: InlineStyleState): void {
  if (rawText.length === 0) {
    return;
  }
  if (style.code || style.isFootnote || style.isMention || !rawText.includes(':')) {
    pushStyledSpan(out, rawText, style);
    return;
  }
  const tokenRe: RegExp = /(?:https?:\/\/|lindo:\/\/|mailto:)[^\s<>()]+|:([a-zA-Z0-9_+-]{1,64}(?::t[2-6])?):/g;
  let cursor: number = 0;
  let plain: string = '';
  let match: RegExpExecArray | null = tokenRe.exec(rawText);
  while (match !== null) {
    plain += rawText.slice(cursor, match.index);
    const code: string = match[1] ?? '';
    if (code.length === 0) {
      plain += match[0];
    } else {
      const customUrl: string = style.href.length === 0 ? LinuxDoEmojiCatalog.registeredImageUrl(code) : '';
      const unicode: string = LinuxDoEmojiCatalog.shortcodeToUnicode(code);
      if (customUrl.startsWith('https://') || customUrl.startsWith('http://')) {
        if (plain.length > 0) {
          pushStyledSpan(out, plain, style);
          plain = '';
        }
        out.push(new RichInlineSpan('emoji', match[0], customUrl));
      } else if (unicode.length > 0) {
        plain += unicode;
      } else {
        plain += match[0];
      }
    }
    cursor = match.index + match[0].length;
    if (tokenRe.lastIndex === match.index) {
      tokenRe.lastIndex += 1;
    }
    match = tokenRe.exec(rawText);
  }
  plain += rawText.slice(cursor);
  if (plain.length > 0) {
    pushStyledSpan(out, plain, style);
  }
}

function trimEdgeSpacesFromSpans(spans: RichInlineSpan[]): RichInlineSpan[] {
  const filtered: RichInlineSpan[] = [];
  for (let i = 0; i < spans.length; i++) {
    const sp: RichInlineSpan = spans[i];
    if (sp.kind === 'emoji' || sp.kind === 'spoiler' || sp.kind === 'image' || sp.text.length > 0) {
      filtered.push(sp);
    }
  }
  while (filtered.length > 0) {
    const first: RichInlineSpan = filtered[0];
    if (first.kind === 'emoji' || first.kind === 'spoiler' || first.kind === 'image' || first.code) {
      break;
    }
    const trimmedStart: string = first.text.replace(/^[ \t]+/, '');
    if (trimmedStart.length === 0) {
      filtered.shift();
    } else {
      first.text = trimmedStart;
      break;
    }
  }
  while (filtered.length > 0) {
    const last: RichInlineSpan = filtered[filtered.length - 1];
    if (last.kind === 'emoji' || last.kind === 'spoiler' || last.kind === 'image' || last.code) {
      break;
    }
    const trimmedEnd: string = last.text.replace(/[ \t]+$/, '');
    if (trimmedEnd.length === 0) {
      filtered.pop();
    } else {
      last.text = trimmedEnd;
      break;
    }
  }
  return filtered;
}

export function parseInlineHtml(rawHtml: string): RichInlineSpan[] {
  const spans: RichInlineSpan[] = [];
  if (!rawHtml || rawHtml.trim().length === 0) {
    return spans;
  }

  const tagRe: RegExp = /<(\/?)([a-zA-Z][a-zA-Z0-9:-]*)([^>]*)>/g;
  const styleStack: InlineStyleState[] = [new InlineStyleState()];
  const tagNameStack: string[] = [];
  let cursor: number = 0;
  let m: RegExpExecArray | null = tagRe.exec(rawHtml);

  while (m !== null) {
    if (m.index > cursor) {
      const rawText: string = decodeHtmlEntities(rawHtml.slice(cursor, m.index));
      const curStyle: InlineStyleState = styleStack[styleStack.length - 1];
      pushStyledTextWithEmojis(spans, rawText, curStyle);
    }

    const fullTag: string = m[0];
    const isClose: boolean = (m[1] ?? '') === '/';
    const tagName: string = (m[2] ?? '').toLowerCase();
    const curStyle: InlineStyleState = styleStack[styleStack.length - 1];
    const tagEnd: number = m.index + fullTag.length;

    if (!isClose) {
      if (tagName === 'br') {
        const brSpan: RichInlineSpan = new RichInlineSpan('text', '\n');
        spans.push(brSpan);
        cursor = tagEnd;
      } else if (tagName === 'script' || tagName === 'style' || tagName === 'noscript' || tagName === 'template') {
        const balanced: BalancedBlockMatch = findMatchingCloseTag(rawHtml, tagName, m.index, tagEnd);
        cursor = balanced.endIndex;
        tagRe.lastIndex = cursor;
      } else if (tagName === 'input' && readAttr(fullTag, 'type').toLowerCase() === 'checkbox') {
        const checked: boolean = /\bchecked\b/i.test(fullTag) && readAttr(fullTag, 'checked').toLowerCase() !== 'false';
        pushStyledSpan(spans, checked ? '☑️ ' : '⬜ ', curStyle);
        cursor = tagEnd;
      } else if (tagName === 'svg') {
        const balanced: BalancedBlockMatch = findMatchingCloseTag(rawHtml, 'svg', m.index, tagEnd);
        const cls: string = readAttr(fullTag, 'class').toLowerCase();
        const useHref: string = (readAttr(balanced.innerHtml, 'href') || readAttr(balanced.innerHtml, 'xlink:href')).toLowerCase();
        let sym: string = '';
        if (curStyle.isHashtag || cls.includes('d-icon-tag') || useHref.includes('tag')) {
          sym = '#';
        } else if (cls.includes('check-square') || cls.includes('square-check') || useHref.includes('check-square') || useHref.includes('square-check')) {
          sym = '☑️ ';
        } else if (cls.includes('far-square') || useHref === '#far-square' || useHref === '#square') {
          sym = '⬜ ';
        } else if (cls.includes('d-icon-lock') || useHref.includes('lock')) {
          sym = '🔒 ';
        } else if (cls.includes('d-icon-thumbtack') || useHref.includes('thumbtack')) {
          sym = '📌 ';
        }
        if (sym.length > 0) {
          const prevText: string = spans.length > 0 ? spans[spans.length - 1].text : '';
          if (sym !== '#' || !prevText.endsWith('#')) {
            pushStyledSpan(spans, sym, curStyle);
          }
        }
        cursor = balanced.endIndex;
        tagRe.lastIndex = cursor;
      } else if (tagName === 'img') {
        const src: string = normalizeAbsoluteLinuxDoUrl(readAttr(fullTag, 'src') || readAttr(fullTag, 'data-src') || readAttr(fullTag, 'data-orig-src'));
        const alt: string = readAttr(fullTag, 'alt').trim();
        const title: string = readAttr(fullTag, 'title').trim();
        if (isEmojiImgTag(fullTag)) {
          const label: string = title.length > 0 ? title : (alt.length > 0 ? alt : ':emoji:');
          const emoSpan: RichInlineSpan = new RichInlineSpan('emoji', label, src);
          emoSpan.largeEmoji = hasClassToken(fullTag, 'only-emoji');
          spans.push(emoSpan);
        } else if (!hasClassToken(fullTag, 'avatar') && !hasClassToken(fullTag, 'site-icon')) {
          const wrapperHint: string = curStyle.isLightbox && curStyle.href.length > 0
            ? ('<a class="lightbox" href="' + curStyle.href.replace(/"/g, '&quot;') + '"></a>')
            : '';
          const extracted: RichImageItem | null = extractImageFromTag(fullTag, wrapperHint, curStyle.href, curStyle.isLightbox);
          if (extracted !== null) {
            const imgSpan: RichInlineSpan = new RichInlineSpan('image', extracted.alt, extracted.url);
            imgSpan.imageAlt = extracted.alt;
            imgSpan.imageFullUrl = extracted.resolvedFullUrl();
            imgSpan.imageWidth = extracted.width;
            imgSpan.imageHeight = extracted.height;
            imgSpan.linkUrl = extracted.linkUrl;
            spans.push(imgSpan);
          } else if (alt.length > 0) {
            pushStyledSpan(spans, '[' + alt + ']', curStyle);
          }
        }
        cursor = tagEnd;
      } else if ((tagName === 'div' || tagName === 'span') &&
        (hasClassToken(fullTag, 'informations') || hasClassToken(fullTag, 'filename') ||
          hasClassToken(fullTag, 'meta'))) {
        const balanced: BalancedBlockMatch = findMatchingCloseTag(rawHtml, tagName, m.index, tagEnd);
        const isUploadMetaBlock: boolean = curStyle.isLightbox ||
          hasClassToken(fullTag, 'informations') ||
          hasClassToken(fullTag, 'filename') ||
          /\b(?:informations|filename|d-icon-far-image|d-icon-discourse-expand)\b/i.test(balanced.innerHtml);
        if (isUploadMetaBlock) {
          cursor = balanced.endIndex;
          tagRe.lastIndex = cursor;
        } else {
          const nextStyle: InlineStyleState = curStyle.clone();
          if (styleStack.length < 24) {
            styleStack.push(nextStyle);
            tagNameStack.push(tagName);
          }
          cursor = tagEnd;
        }
      } else if ((tagName === 'span' || tagName === 'div') &&
        (hasClassToken(fullTag, 'spoiler') || hasClassToken(fullTag, 'spoiled') || hasClassToken(fullTag, 'spoilered'))) {
        const balanced: BalancedBlockMatch = findMatchingCloseTag(rawHtml, tagName, m.index, tagEnd);
        const spoilerText: string = stripHtmlToPlainText(balanced.innerHtml, false);
        if (spoilerText.length > 0) {
          spans.push(new RichInlineSpan('spoiler', spoilerText));
        }
        cursor = balanced.endIndex;
        tagRe.lastIndex = cursor;
      } else if (!fullTag.endsWith('/>') && tagName !== 'hr' && tagName !== 'meta' && tagName !== 'link' && tagName !== 'source') {
        const nextStyle: InlineStyleState = curStyle.clone();
        const colors: string[] = extractInlineColors(fullTag, tagName);
        if (colors[0].length > 0) {
          nextStyle.colorHex = colors[0];
        }
        if (colors[1].length > 0) {
          nextStyle.bgColorHex = colors[1];
        }
        if (tagName === 'strong' || tagName === 'b') {
          nextStyle.bold = true;
        } else if (tagName === 'em' || tagName === 'i') {
          nextStyle.italic = true;
        } else if (tagName === 's' || tagName === 'del' || tagName === 'strike') {
          nextStyle.strike = true;
        } else if (tagName === 'u' || tagName === 'ins') {
          nextStyle.underline = true;
        } else if (tagName === 'mark') {
          if (nextStyle.bgColorHex.length === 0) {
            nextStyle.bgColorHex = '#4DF59E0B';
          }
        } else if (tagName === 'code' || tagName === 'kbd') {
          nextStyle.code = true;
        } else if (tagName === 'a') {
          const href: string = resolveLinkUrlPreservingSpecial(readAttr(fullTag, 'href'));
          nextStyle.href = href;
          if (hasClassToken(fullTag, 'lightbox')) {
            nextStyle.isLightbox = true;
          } else if (hasClassToken(fullTag, 'mention')) {
            nextStyle.isMention = true;
          } else if (hasClassToken(fullTag, 'hashtag-cooked')) {
            nextStyle.isHashtag = true;
          } else if (href.startsWith('#fn') || hasClassToken(fullTag, 'footnote-ref')) {
            nextStyle.isFootnote = true;
          }
        } else if (tagName === 'sup' && hasClassToken(fullTag, 'footnote-ref')) {
          nextStyle.isFootnote = true;
        }
        if (styleStack.length < 24) {
          styleStack.push(nextStyle);
          tagNameStack.push(tagName);
        }
        cursor = tagEnd;
      } else {
        cursor = tagEnd;
      }
    } else {
      // Close tag: unwind matching tag from stack
      for (let si = tagNameStack.length - 1; si >= 0; si--) {
        if (tagNameStack[si] === tagName) {
          tagNameStack.splice(si, tagNameStack.length - si);
          styleStack.splice(si + 1, styleStack.length - (si + 1));
          break;
        }
      }
      cursor = tagEnd;
    }

    if (tagRe.lastIndex === m.index) {
      tagRe.lastIndex += 1;
    }
    m = tagRe.exec(rawHtml);
  }

  if (cursor < rawHtml.length) {
    const tailRaw: string = decodeHtmlEntities(rawHtml.slice(cursor));
    const curStyle: InlineStyleState = styleStack[styleStack.length - 1];
    pushStyledTextWithEmojis(spans, tailRaw, curStyle);
  }

  // Upgrade @username links to mentions if class wasn't explicitly set
  for (let i = 0; i < spans.length; i++) {
    const sp: RichInlineSpan = spans[i];
    if (sp.kind === 'link' && sp.text.startsWith('@') && sp.url.includes('/u/')) {
      sp.kind = 'mention';
    } else if (sp.kind === 'link' && (sp.url.startsWith('#fn') || sp.url.startsWith('#footnote'))) {
      sp.kind = 'footnote';
    }
  }

  const trimmed: RichInlineSpan[] = trimEdgeSpacesFromSpans(spans);
  let emojiCount: number = 0;
  let onlyEmojis: boolean = true;
  for (let i = 0; i < trimmed.length; i++) {
    const sp: RichInlineSpan = trimmed[i];
    if (sp.kind === 'emoji') {
      emojiCount += 1;
    } else if (sp.text.trim().length > 0) {
      onlyEmojis = false;
      break;
    }
  }
  if (onlyEmojis && emojiCount >= 1 && emojiCount <= 3) {
    for (let i = 0; i < trimmed.length; i++) {
      if (trimmed[i].kind === 'emoji') {
        trimmed[i].largeEmoji = true;
      }
    }
  }
  return trimmed;
}

function parseDimsFromDiscourseImageUrl(urlOrSrcset: string): number[] {
  const text: string = urlOrSrcset.trim();
  if (text.length === 0) {
    return [0, 0];
  }
  const m: RegExpExecArray | null = /[_-](\d{2,5})x(\d{2,5})\.(?:png|jpe?g|webp|gif|avif)(?:[?#\s,]|$)/i.exec(text);
  if (m === null) {
    return [0, 0];
  }
  const w: number = Number(m[1] ?? '0') || 0;
  const h: number = Number(m[2] ?? '0') || 0;
  if (w >= 48 && w <= 20000 && h >= 48 && h <= 20000) {
    return [w, h];
  }
  return [0, 0];
}

function extractBestSrcsetUrls(srcset: string): string[] {
  if (srcset.trim().length === 0) {
    return ['', ''];
  }
  const parts: string[] = srcset.split(',');
  const urls: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const u: string = parts[i].trim().split(/\s+/)[0] ?? '';
    if (u.length > 0) {
      urls.push(u);
    }
  }
  if (urls.length === 0) {
    return ['', ''];
  }
  const midIdx: number = Math.min(1, urls.length - 1);
  return [urls[midIdx], urls[urls.length - 1]];
}

function extractImageFromTag(
  imgHtml: string,
  wrapperHtml: string = '',
  parentLinkHref: string = '',
  isLightboxLink: boolean = false
): RichImageItem | null {
  if (hasClassToken(imgHtml, 'emoji') || hasClassToken(imgHtml, 'avatar') || hasClassToken(imgHtml, 'site-icon')) {
    return null;
  }
  const rawSrc: string = readAttr(imgHtml, 'src').trim();
  const dataSrc: string = readAttr(imgHtml, 'data-src').trim();
  const dataLargeSrc: string = readAttr(imgHtml, 'data-large-src').trim();
  const dataOrigSrc: string = readAttr(imgHtml, 'data-orig-src').trim();
  const srcset: string = readAttr(imgHtml, 'srcset');
  const srcsetPair: string[] = extractBestSrcsetUrls(srcset);
  const midSrcset: string = srcsetPair[0];
  const bestSrcset: string = srcsetPair[1];

  let lightboxHref: string = '';
  if (wrapperHtml.length > 0) {
    const aTagRe: RegExp = /<a\b[^>]*>/gi;
    let am: RegExpExecArray | null = aTagRe.exec(wrapperHtml);
    while (am !== null) {
      const aOpen: string = am[0];
      if (hasClassToken(aOpen, 'lightbox')) {
        const hrefVal: string = readAttr(aOpen, 'href').trim();
        if (hrefVal.length > 0) {
          lightboxHref = hrefVal;
          break;
        }
      }
      if (aTagRe.lastIndex === am.index) {
        aTagRe.lastIndex += 1;
      }
      am = aTagRe.exec(wrapperHtml);
    }
  }

  let externalLinkUrl: string = '';
  if (isLightboxLink && parentLinkHref.length > 0) {
    if (lightboxHref.length === 0) {
      lightboxHref = parentLinkHref;
    }
  } else if (parentLinkHref.length > 0 && !isImageAssetUrl(parentLinkHref)) {
    externalLinkUrl = normalizeAbsoluteLinuxDoUrl(parentLinkHref);
  } else if (parentLinkHref.length > 0 && lightboxHref.length === 0 && isImageAssetUrl(parentLinkHref)) {
    lightboxHref = parentLinkHref;
  }

  const displayRaw: string = midSrcset || rawSrc || dataSrc || dataLargeSrc || bestSrcset || lightboxHref || dataOrigSrc;
  const fullRaw: string = lightboxHref || dataOrigSrc || dataLargeSrc || bestSrcset || rawSrc || dataSrc;

  const displayUrl: string = normalizeAbsoluteLinuxDoUrl(displayRaw);
  const fullUrl: string = normalizeAbsoluteLinuxDoUrl(fullRaw) || displayUrl;
  if (displayUrl.length === 0) {
    return null;
  }
  if (displayUrl.includes('/user_avatar/') && /\/\d+\//.test(displayUrl) && parseIntAttr(imgHtml, 'width') <= 48) {
    return null;
  }

  // 4-tier dimension extraction (1:1 Android extractImageDimensionsFromElement)
  let w: number = parseIntAttr(imgHtml, 'width');
  let h: number = parseIntAttr(imgHtml, 'height');
  if (w === 0 || h === 0) {
    const styleAttr: string = readAttr(imgHtml, 'style');
    if (styleAttr.length > 0) {
      const swM: RegExpExecArray | null = /(?:^|;)\s*width\s*:\s*(\d+(?:\.\d+)?)px\b/i.exec(styleAttr);
      const shM: RegExpExecArray | null = /(?:^|;)\s*height\s*:\s*(\d+(?:\.\d+)?)px\b/i.exec(styleAttr);
      const sw: number = swM !== null ? parsePositiveImgDim(swM[1] ?? '') : 0;
      const sh: number = shM !== null ? parsePositiveImgDim(shM[1] ?? '') : 0;
      if (sw > 0 && sh > 0) {
        w = sw;
        h = sh;
      }
    }
  }
  if (w === 0 || h === 0) {
    const dw: number = parsePositiveImgDim(readAttr(imgHtml, 'data-thumbnail-width') || readAttr(imgHtml, 'data-width'));
    const dh: number = parsePositiveImgDim(readAttr(imgHtml, 'data-thumbnail-height') || readAttr(imgHtml, 'data-height'));
    if (dw > 0 && dh > 0) {
      w = dw;
      h = dh;
    }
  }
  if (w === 0 || h === 0) {
    const urlDims: number[] = parseDimsFromDiscourseImageUrl(displayUrl);
    if (urlDims[0] > 0 && urlDims[1] > 0) {
      w = urlDims[0];
      h = urlDims[1];
    } else {
      const srcDims: number[] = parseDimsFromDiscourseImageUrl(rawSrc || srcset);
      if (srcDims[0] > 0 && srcDims[1] > 0) {
        w = srcDims[0];
        h = srcDims[1];
      }
    }
  }
  if ((w === 0 || h === 0) && wrapperHtml.length > 0) {
    const infoM: RegExpExecArray | null = /class="[^"]*\binformations\b[^"]*"[^>]*>([\s\S]*?)<\/span>/i.exec(wrapperHtml);
    const infoText: string = infoM !== null ? stripHtmlToPlainText(infoM[1] ?? '', false) : '';
    const dimM: RegExpExecArray | null = /(\d{2,5})\s*[×xX]\s*(\d{2,5})/.exec(infoText);
    if (dimM !== null) {
      const mw: number = parsePositiveImgDim(dimM[1] ?? '');
      const mh: number = parsePositiveImgDim(dimM[2] ?? '');
      if (mw > 0 && mh > 0) {
        w = mw;
        h = mh;
      }
    }
  }

  const alt: string = readAttr(imgHtml, 'alt');
  return new RichImageItem(displayUrl, alt, w, h, fullUrl, externalLinkUrl);
}

function appendOrMergeImage(out: RichBlockNode[], item: RichImageItem): void {
  if (out.length > 0 && out[out.length - 1].kind === 'image_gallery') {
    out[out.length - 1].images.push(item);
    return;
  }
  const gal: RichBlockNode = new RichBlockNode();
  gal.kind = 'image_gallery';
  gal.images.push(item);
  out.push(gal);
}

function friendlyMediaLabel(rawUrl: string, kind: 'audio' | 'video' | 'iframe', fallbackTitle: string): string {
  if (fallbackTitle.trim().length > 0) {
    return fallbackTitle.trim();
  }
  if (kind === 'audio') {
    return '音频';
  }
  const hostM: RegExpExecArray | null = /^https?:\/\/([^/]+)/i.exec(rawUrl);
  const host: string = hostM !== null ? (hostM[1] ?? '').toLowerCase() : '';
  if (host.includes('bilibili.com') || host.includes('b23.tv')) {
    return 'Bilibili 视频';
  }
  if (host.includes('youtube.com') || host.includes('youtu.be')) {
    return 'YouTube 视频';
  }
  if (host.includes('vimeo.com')) {
    return 'Vimeo 视频';
  }
  if (host.includes('codepen.io')) {
    return 'CodePen 演示';
  }
  if (host.includes('codesandbox.io')) {
    return 'CodeSandbox 演示';
  }
  if (host.includes('music.163.com')) {
    return '网易云音乐';
  }
  if (host.length > 0 && kind === 'iframe') {
    return '嵌入内容 · ' + host.replace(/^www\./, '');
  }
  return '视频或嵌入内容';
}

function parseTableBlock(tableHtml: string): RichBlockNode {
  const node: RichBlockNode = new RichBlockNode();
  node.kind = 'table';
  const rowPattern: RegExp = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
  let rm: RegExpExecArray | null = rowPattern.exec(tableHtml);
  let rowIndex: number = 0;
  while (rm !== null) {
    const rowInner: string = rm[1] ?? '';
    const cells: string[] = [];
    const richCells: Array<RichInlineSpan[]> = [];
    let hasTh: boolean = false;
    const cellPattern: RegExp = /<(th|td)\b[^>]*>([\s\S]*?)<\/\1>/gi;
    let cm: RegExpExecArray | null = cellPattern.exec(rowInner);
    while (cm !== null) {
      if ((cm[1] ?? '').toLowerCase() === 'th') {
        hasTh = true;
      }
      const cellBody: string = cm[2] ?? '';
      cells.push(stripHtmlToPlainText(cellBody, false));
      const spans: RichInlineSpan[] = parseInlineHtml(cellBody);
      richCells.push(spans.length > 0 ? spans : [new RichInlineSpan('text', stripHtmlToPlainText(cellBody, false))]);
      if (cellPattern.lastIndex === cm.index) {
        cellPattern.lastIndex += 1;
      }
      cm = cellPattern.exec(rowInner);
    }
    if (cells.length > 0) {
      if (hasTh && node.tableHeaders.length === 0 && rowIndex === 0) {
        node.tableHeaders = cells;
        node.tableHeaderRich = richCells;
      } else {
        node.tableRows.push(cells);
        node.tableRowsRich.push(richCells);
      }
      rowIndex += 1;
    }
    if (rowPattern.lastIndex === rm.index) {
      rowPattern.lastIndex += 1;
    }
    rm = rowPattern.exec(tableHtml);
  }
  return node;
}

function isDecorativeOneboxImage(imgTag: string): boolean {
  return hasClassToken(imgTag, 'site-icon') ||
    hasClassToken(imgTag, 'avatar') ||
    hasClassToken(imgTag, 'onebox-avatar') ||
    hasClassToken(imgTag, 'emoji') ||
    hasClassToken(imgTag, 'favicon');
}

function extractOneboxCoverImageUrl(oneboxHtml: string): string {
  // 1:1 对齐 Android cee1eac Onebox 封面图提取优先级：
  // .aspect-image-full-size img -> .aspect-image img -> img.onebox-full-image -> img.thumbnail -> 首张非装饰性 .onebox-body img
  const bodyM: RegExpExecArray | null = /<div\b[^>]*class="[^"]*\bonebox-body\b[^"]*"[^>]*>/i.exec(oneboxHtml);
  const scopeHtml: string = bodyM !== null
    ? findMatchingCloseTag(oneboxHtml, 'div', bodyM.index, bodyM.index + bodyM[0].length).innerHtml
    : oneboxHtml;
  const pickFromContainer = (clsToken: string): string => {
    const divRe: RegExp = /<div\b[^>]*>/gi;
    let dm: RegExpExecArray | null = divRe.exec(scopeHtml);
    while (dm !== null) {
      if (hasClassToken(dm[0], clsToken)) {
        const bal: BalancedBlockMatch = findMatchingCloseTag(scopeHtml, 'div', dm.index, dm.index + dm[0].length);
        const im: RegExpExecArray | null = /<img\b[^>]*>/i.exec(bal.innerHtml);
        if (im !== null && !isDecorativeOneboxImage(im[0])) {
          const src: string = (readAttr(im[0], 'src') || readAttr(im[0], 'data-src')).trim();
          if (src.length > 0) {
            return normalizeAbsoluteLinuxDoUrl(src);
          }
        }
      }
      if (divRe.lastIndex === dm.index) {
        divRe.lastIndex += 1;
      }
      dm = divRe.exec(scopeHtml);
    }
    return '';
  };
  const fullSize: string = pickFromContainer('aspect-image-full-size');
  if (fullSize.length > 0) {
    return fullSize;
  }
  const aspectImg: string = pickFromContainer('aspect-image');
  if (aspectImg.length > 0) {
    return aspectImg;
  }
  let fullImgCandidate: string = '';
  let thumbCandidate: string = '';
  let fallbackCandidate: string = '';
  const imgRe: RegExp = /<img\b[^>]*>/gi;
  let im: RegExpExecArray | null = imgRe.exec(scopeHtml);
  while (im !== null) {
    const tag: string = im[0];
    if (!isDecorativeOneboxImage(tag)) {
      const src: string = (readAttr(tag, 'src') || readAttr(tag, 'data-src')).trim();
      if (src.length > 0) {
        const norm: string = normalizeAbsoluteLinuxDoUrl(src);
        if (hasClassToken(tag, 'onebox-full-image') && fullImgCandidate.length === 0) {
          fullImgCandidate = norm;
        } else if (hasClassToken(tag, 'thumbnail') && thumbCandidate.length === 0) {
          thumbCandidate = norm;
        } else if (fallbackCandidate.length === 0) {
          fallbackCandidate = norm;
        }
      }
    }
    if (imgRe.lastIndex === im.index) {
      imgRe.lastIndex += 1;
    }
    im = imgRe.exec(scopeHtml);
  }
  return fullImgCandidate || thumbCandidate || fallbackCandidate;
}

function parseOneboxBlock(oneboxHtml: string): RichBlockNode {
  const node: RichBlockNode = new RichBlockNode();
  node.kind = 'onebox';
  const domainMatch: RegExpExecArray | null = /<header[^>]*class="[^"]*source[^"]*"[^>]*>[\s\S]*?<a[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/i.exec(oneboxHtml);
  if (domainMatch !== null) {
    node.oneboxUrl = normalizeAbsoluteLinuxDoUrl(decodeHtmlEntities(domainMatch[1] ?? ''));
    node.oneboxDomain = stripHtmlToPlainText(domainMatch[2] ?? '', false);
  } else {
    const dataSrc: string = readAttr(oneboxHtml, 'data-onebox-src');
    node.oneboxUrl = normalizeAbsoluteLinuxDoUrl(dataSrc);
    const firstLink: RegExpExecArray | null = /<a[^>]*href="([^"]+)"/i.exec(oneboxHtml);
    if (node.oneboxUrl.length === 0 && firstLink !== null) {
      node.oneboxUrl = normalizeAbsoluteLinuxDoUrl(decodeHtmlEntities(firstLink[1] ?? ''));
    }
    const hostM: RegExpExecArray | null = /^https?:\/\/([^/]+)/i.exec(node.oneboxUrl);
    node.oneboxDomain = hostM !== null ? (hostM[1] ?? 'linux.do') : 'linux.do';
  }
  const h3Match: RegExpExecArray | null = /<h[34][^>]*>([\s\S]*?)<\/h[34]>/i.exec(oneboxHtml);
  node.oneboxTitle = h3Match !== null ? stripHtmlToPlainText(h3Match[1] ?? '', false) : node.oneboxUrl;
  const pMatch: RegExpExecArray | null = /<p[^>]*>([\s\S]*?)<\/p>/i.exec(oneboxHtml);
  node.oneboxDesc = pMatch !== null ? stripHtmlToPlainText(pMatch[1] ?? '', false) : '';
  node.oneboxImageUrl = extractOneboxCoverImageUrl(oneboxHtml);
  return node;
}

function mapObsidianCalloutKind(rawType: string): string {
  const lower: string = rawType.trim().toLowerCase();
  if (lower === 'tip' || lower === 'hint' || lower === 'success' || lower === 'check' || lower === 'done' || lower === 'example') {
    return 'TIP';
  }
  if (lower === 'important' || lower === 'abstract' || lower === 'summary' || lower === 'tldr' || lower === 'question' || lower === 'help' || lower === 'faq') {
    return 'IMPORTANT';
  }
  if (lower === 'warning' || lower === 'attention') {
    return 'WARNING';
  }
  if (lower === 'caution' || lower === 'danger' || lower === 'error' || lower === 'failure' || lower === 'fail' || lower === 'bug') {
    return 'CAUTION';
  }
  if (lower === 'quote' || lower === 'cite') {
    return 'QUOTE';
  }
  return 'NOTE';
}

function defaultCalloutTitle(kind: string): string {
  const k: string = kind.toUpperCase();
  if (k === 'LOTTERY') {
    return '社区抽奖活动';
  }
  if (k === 'WARNING') {
    return '注意';
  }
  if (k === 'IMPORTANT') {
    return '重要';
  }
  if (k === 'TIP') {
    return '提示';
  }
  if (k === 'CAUTION') {
    return '警告';
  }
  if (k === 'QUOTE') {
    return '摘录';
  }
  return '说明';
}

function tryParseObsidianCalloutHtml(innerHtml: string, depth: number): RichBlockNode | null {
  const firstPM: RegExpExecArray | null = /^\s*<p\b[^>]*>([\s\S]*?)<\/p>/i.exec(innerHtml);
  if (firstPM === null) {
    return null;
  }
  const pBody: string = firstPM[1] ?? '';
  const strippedFirstLine: string = decodeHtmlEntities(pBody.replace(/<br\s*\/?>[\s\S]*$/i, '').replace(/<[^>]+>/g, '')).split('\n')[0] ?? '';
  const calloutRe: RegExp = /^\s*\[!(note|info|todo|tip|hint|important|success|check|done|warning|caution|attention|danger|error|failure|fail|bug|example|quote|cite|abstract|summary|tldr|question|help|faq)\]([+-])?(?:[ \t]+([^\r\n]*))?/i;
  const cm: RegExpExecArray | null = calloutRe.exec(strippedFirstLine);
  if (cm === null) {
    return null;
  }
  const node: RichBlockNode = new RichBlockNode();
  node.kind = 'callout';
  node.calloutKind = mapObsidianCalloutKind(cm[1] ?? 'note');
  const foldFlag: string = cm[2] ?? '';
  const customTitle: string = (cm[3] ?? '').trim();
  node.calloutTitle = customTitle.length > 0 ? customTitle : defaultCalloutTitle(node.calloutKind);
  node.calloutCollapsible = foldFlag === '+' || foldFlag === '-';
  node.calloutDefaultExpanded = foldFlag !== '-';

  const restAfterFirstP: string = innerHtml.slice(firstPM[0].length);
  const brIdx: number = pBody.search(/<br\s*\/?>|\n/i);
  const firstPRemainder: string = brIdx >= 0 ? pBody.slice(brIdx).replace(/^<br\s*\/?>/i, '').trim() : '';
  const bodyHtml: string = (firstPRemainder.length > 0 ? '<p>' + firstPRemainder + '</p>' : '') + restAfterFirstP;
  node.innerBlocks = parseDiscourseCookedDepth(bodyHtml, depth + 1);
  return node;
}

function parseParagraphWithImages(pBody: string, out: RichBlockNode[]): void {
  const imgOrLinkImgRe: RegExp = /<a\b[^>]*>\s*<img\b[^>]*>(?:\s*<\/a>)?|<img\b[^>]*>/gi;
  let pCursor: number = 0;
  let im: RegExpExecArray | null = imgOrLinkImgRe.exec(pBody);
  let pushedNonEmojiImage: boolean = false;

  while (im !== null) {
    let token: string = im[0];
    let imgTag: string = token;
    let linkHref: string = '';
    if (token.toLowerCase().startsWith('<a')) {
      const aOpenM: RegExpExecArray | null = /^<a\b[^>]*>/i.exec(token);
      const innerImgM: RegExpExecArray | null = /<img\b[^>]*>/i.exec(token);
      if (aOpenM !== null) {
        linkHref = readAttr(aOpenM[0], 'href');
        if (hasClassToken(aOpenM[0], 'lightbox') && !/<\/a>$/i.test(token)) {
          const linked: BalancedBlockMatch = findMatchingCloseTag(pBody, 'a', im.index, im.index + aOpenM[0].length);
          if (/<\/a\s*>$/i.test(linked.fullHtml)) {
            // Discourse adds a metadata node after the preview image inside this link.
            token = linked.fullHtml;
          }
        }
      }
      imgTag = innerImgM !== null ? innerImgM[0] : '';
    }
    const candidate: RichImageItem | null = imgTag.length > 0 ? extractImageFromTag(imgTag, token, linkHref) : null;
    if (candidate !== null) {
      if (im.index > pCursor) {
        const beforeSpans: RichInlineSpan[] = parseInlineHtml(pBody.slice(pCursor, im.index));
        if (beforeSpans.length > 0) {
          const pBefore: RichBlockNode = new RichBlockNode();
          pBefore.kind = 'paragraph';
          pBefore.spans = beforeSpans;
          out.push(pBefore);
        }
      }
      appendOrMergeImage(out, candidate);
      pushedNonEmojiImage = true;
      pCursor = im.index + token.length;
      imgOrLinkImgRe.lastIndex = pCursor;
    }
    if (imgOrLinkImgRe.lastIndex === im.index) {
      imgOrLinkImgRe.lastIndex += 1;
    }
    im = imgOrLinkImgRe.exec(pBody);
  }

  if (!pushedNonEmojiImage) {
    const spans: RichInlineSpan[] = parseInlineHtml(pBody);
    if (spans.length > 0) {
      const pn: RichBlockNode = new RichBlockNode();
      pn.kind = 'paragraph';
      pn.spans = spans;
      out.push(pn);
    }
  } else if (pCursor < pBody.length) {
    const tailSpans: RichInlineSpan[] = parseInlineHtml(pBody.slice(pCursor));
    if (tailSpans.length > 0) {
      const pnTail: RichBlockNode = new RichBlockNode();
      pnTail.kind = 'paragraph';
      pnTail.spans = tailSpans;
      out.push(pnTail);
    }
  }
}

function isHiddenHtmlElementTag(openTag: string): boolean {
  // 仅匹配独立 HTML 布尔属性 `hidden`（排除 style="overflow: hidden" / class="overflow-hidden" / data-state="hidden"）
  const withoutQuotedVals: string = openTag.replace(/"[^"]*"|'[^']*'/g, '""');
  if (/(?:\s)hidden(?:\s*=|\s|\/|>)/i.test(withoutQuotedVals)) {
    return true;
  }
  const styleVal: string = readAttr(openTag, 'style');
  if (styleVal.length > 0 && /(?:^|;)\s*display\s*:\s*none\b/i.test(styleVal)) {
    return true;
  }
  return false;
}

function extractTopLevelLiInnerList(listInnerHtml: string): string[] {
  const items: string[] = [];
  const liOpenRe: RegExp = /<li\b[^>]*>/gi;
  let cursor: number = 0;
  let m: RegExpExecArray | null = liOpenRe.exec(listInnerHtml);
  while (m !== null) {
    if (m.index < cursor) {
      liOpenRe.lastIndex = cursor;
      m = liOpenRe.exec(listInnerHtml);
      continue;
    }
    const openEnd: number = m.index + m[0].length;
    const bal: BalancedBlockMatch = findMatchingCloseTag(listInnerHtml, 'li', m.index, openEnd);
    items.push(bal.innerHtml);
    cursor = bal.endIndex;
    liOpenRe.lastIndex = cursor;
    m = liOpenRe.exec(listInnerHtml);
  }
  return items;
}

function parseDiscourseCookedDepth(cookedHtml: string, depth: number): RichBlockNode[] {
  const out: RichBlockNode[] = [];
  if (!cookedHtml || cookedHtml.trim().length === 0) {
    return out;
  }
  if (depth > MAX_PARSE_DEPTH) {
    const plain: string = stripHtmlToPlainText(cookedHtml, true);
    if (plain.length > 0) {
      const pn: RichBlockNode = new RichBlockNode();
      pn.kind = 'paragraph';
      pn.spans = [new RichInlineSpan('text', plain)];
      out.push(pn);
    }
    return out;
  }

  // Scan top-level HTML opening tags with balanced tag extraction
  const openTagRe: RegExp = /<([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>/g;
  let cursor: number = 0;
  let m: RegExpExecArray | null = openTagRe.exec(cookedHtml);

  while (m !== null) {
    const tagStart: number = m.index;
    const fullOpenTag: string = m[0];
    const tagEnd: number = tagStart + fullOpenTag.length;
    const tagName: string = (m[1] ?? '').toLowerCase();
    const isLightboxLink: boolean = tagName === 'a' && hasClassToken(fullOpenTag, 'lightbox');

    const isBlockCandidate: boolean =
      tagName === 'div' ||
      tagName === 'aside' ||
      tagName === 'pre' ||
      tagName === 'details' ||
      tagName === 'blockquote' ||
      tagName === 'table' ||
      tagName === 'ul' ||
      tagName === 'ol' ||
      tagName === 'p' ||
      tagName === 'hr' ||
      tagName === 'audio' ||
      tagName === 'video' ||
      tagName === 'iframe' ||
      tagName === 'section' ||
      tagName === 'figure' ||
      tagName === 'script' ||
      tagName === 'style' ||
      tagName === 'noscript' ||
      tagName === 'template' ||
      isLightboxLink ||
      /^h[1-6]$/.test(tagName) ||
      (tagName === 'img' && !isEmojiImgTag(fullOpenTag));

    if (!isBlockCandidate) {
      if (openTagRe.lastIndex === m.index) {
        openTagRe.lastIndex += 1;
      }
      m = openTagRe.exec(cookedHtml);
      continue;
    }

    if (tagStart > cursor) {
      const gapHtml: string = cookedHtml.slice(cursor, tagStart);
      if (gapHtml.trim().length > 0) {
        parseParagraphWithImages(gapHtml, out);
      }
    }

    if (tagName === 'hr') {
      const dn: RichBlockNode = new RichBlockNode();
      dn.kind = 'divider';
      out.push(dn);
      cursor = tagEnd;
      openTagRe.lastIndex = cursor;
      m = openTagRe.exec(cookedHtml);
      continue;
    }

    if (tagName === 'img') {
      const imgItem: RichImageItem | null = extractImageFromTag(fullOpenTag);
      if (imgItem !== null) {
        appendOrMergeImage(out, imgItem);
      }
      cursor = tagEnd;
      openTagRe.lastIndex = cursor;
      m = openTagRe.exec(cookedHtml);
      continue;
    }

    const balanced: BalancedBlockMatch = fullOpenTag.endsWith('/>')
      ? new BalancedBlockMatch(tagName, fullOpenTag, '', fullOpenTag, tagStart, tagEnd)
      : findMatchingCloseTag(cookedHtml, tagName, tagStart, tagEnd);

    if (tagName === 'script' || tagName === 'style' || tagName === 'noscript' || tagName === 'template' ||
      isHiddenHtmlElementTag(fullOpenTag) || hasClassToken(fullOpenTag, 'meta')) {
      // Skip non-content / hidden / lightbox meta blocks
    } else if (tagName === 'div' && hasClassToken(fullOpenTag, 'poll')) {
      const pNode: RichBlockNode = new RichBlockNode();
      pNode.kind = 'poll';
      pNode.pollName = readAttr(fullOpenTag, 'data-poll-name') || 'poll';
      const titleFromAttr: string = readAttr(fullOpenTag, 'data-poll-title');
      let parsedPollTitle: string = '';
      if (titleFromAttr.length === 0) {
        const titleOpenM: RegExpExecArray | null = /<([a-z][a-z0-9]*)\b[^>]*class="[^"]*\bpoll-title\b[^"]*"[^>]*>/i.exec(balanced.innerHtml);
        if (titleOpenM !== null) {
          const tTag: string = (titleOpenM[1] ?? 'div').toLowerCase();
          const tBal: BalancedBlockMatch = findMatchingCloseTag(
            balanced.innerHtml,
            tTag,
            titleOpenM.index,
            titleOpenM.index + titleOpenM[0].length
          );
          parsedPollTitle = stripHtmlToPlainText(tBal.innerHtml, false).trim();
        }
      }
      pNode.pollTitle = titleFromAttr.length > 0
        ? titleFromAttr
        : (parsedPollTitle.length > 0 ? parsedPollTitle : '社区投票');
      pNode.pollMultiple = readAttr(fullOpenTag, 'data-poll-type').toLowerCase() === 'multiple';
      pNode.pollMin = pNode.pollMultiple ? Math.max(1, parseIntAttr(fullOpenTag, 'data-poll-min') || 1) : 1;
      pNode.pollMax = pNode.pollMultiple ? Math.max(pNode.pollMin, parseIntAttr(fullOpenTag, 'data-poll-max') || 99) : 1;
      pNode.pollClosed = readAttr(fullOpenTag, 'data-poll-status').toLowerCase() === 'closed';
      const optRe: RegExp = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
      let om: RegExpExecArray | null = optRe.exec(balanced.innerHtml);
      while (om !== null) {
        const optText: string = stripHtmlToPlainText(om[1] ?? '', false);
        if (optText.length > 0) {
          pNode.pollFallbackOptions.push(optText);
        }
        if (optRe.lastIndex === om.index) {
          optRe.lastIndex += 1;
        }
        om = optRe.exec(balanced.innerHtml);
      }
      out.push(pNode);
    } else if (tagName === 'div' && (hasClassToken(fullOpenTag, 'math') || hasClassToken(fullOpenTag, 'math-container') || hasClassToken(fullOpenTag, 'katex'))) {
      const mathText: string = readAttr(fullOpenTag, 'data-math').trim() || stripHtmlToPlainText(balanced.innerHtml, true);
      if (mathText.length > 0) {
        const mn: RichBlockNode = new RichBlockNode();
        mn.kind = 'math';
        mn.lang = 'latex';
        mn.text = mathText;
        out.push(mn);
      }
    } else if (tagName === 'div' && hasClassToken(fullOpenTag, 'video-placeholder-container') && readAttr(fullOpenTag, 'data-video-src').length > 0) {
      const mediaNode: RichBlockNode = new RichBlockNode();
      mediaNode.kind = 'media';
      mediaNode.mediaKind = 'video';
      mediaNode.mediaMimeType = 'video/mp4';
      mediaNode.mediaUrl = normalizeAbsoluteLinuxDoUrl(readAttr(fullOpenTag, 'data-video-src'));
      const rawPoster: string = readAttr(fullOpenTag, 'data-thumbnail-src') || readAttr(fullOpenTag, 'data-poster');
      mediaNode.mediaPosterUrl = rawPoster.length > 0 ? normalizeAbsoluteLinuxDoUrl(rawPoster) : '';
      mediaNode.mediaLabel = friendlyMediaLabel(mediaNode.mediaUrl, 'video', readAttr(fullOpenTag, 'title'));
      out.push(mediaNode);
    } else if (tagName === 'audio' || tagName === 'video' || tagName === 'iframe') {
      const mediaNode: RichBlockNode = new RichBlockNode();
      mediaNode.kind = 'media';
      mediaNode.mediaKind = tagName === 'audio' ? 'audio' : (tagName === 'video' ? 'video' : 'iframe');
      let rawSrc: string = readAttr(fullOpenTag, 'src') || readAttr(fullOpenTag, 'data');
      let rawMime: string = readAttr(fullOpenTag, 'type');
      if (rawSrc.length === 0) {
        const srcRe: RegExp = /<source\b[^>]*>/gi;
        let srcMatch: RegExpExecArray | null = null;
        while ((srcMatch = srcRe.exec(balanced.innerHtml)) !== null) {
          const candSrc: string = readAttr(srcMatch[0], 'src').trim();
          const candMime: string = readAttr(srcMatch[0], 'type').trim();
          if (candSrc.length > 0) {
            rawSrc = candSrc;
            if (candMime.length > 0) {
              rawMime = candMime;
            }
            break;
          }
        }
      } else if (rawMime.length === 0) {
        const srcM: RegExpExecArray | null = /<source\b[^>]*>/i.exec(balanced.innerHtml);
        if (srcM !== null) {
          rawMime = readAttr(srcM[0], 'type');
        }
      }
      mediaNode.mediaUrl = rawSrc.length > 0 ? normalizeAbsoluteLinuxDoUrl(rawSrc) : '';
      mediaNode.mediaMimeType = rawMime.trim().toLowerCase();
      if (tagName === 'video') {
        const rawPoster: string = readAttr(fullOpenTag, 'poster') || readAttr(fullOpenTag, 'data-poster') || readAttr(fullOpenTag, 'data-thumbnail-src');
        mediaNode.mediaPosterUrl = rawPoster.length > 0 ? normalizeAbsoluteLinuxDoUrl(rawPoster) : '';
      }
      mediaNode.mediaLabel = friendlyMediaLabel(mediaNode.mediaUrl, mediaNode.mediaKind, readAttr(fullOpenTag, 'title'));
      out.push(mediaNode);
    } else if (isLightboxLink || (tagName === 'div' && hasClassToken(fullOpenTag, 'lightbox-wrapper'))) {
      const imgM: RegExpExecArray | null = /<img\b[^>]*>/i.exec(balanced.innerHtml);
      if (imgM !== null) {
        const imgItem: RichImageItem | null = extractImageFromTag(imgM[0], balanced.fullHtml);
        if (imgItem !== null) {
          appendOrMergeImage(out, imgItem);
        }
      }
    } else if (tagName === 'div' && (hasClassToken(fullOpenTag, 'spoiler') || hasClassToken(fullOpenTag, 'spoiled') || hasClassToken(fullOpenTag, 'spoilered'))) {
      const spBlock: RichBlockNode = new RichBlockNode();
      spBlock.kind = 'spoiler_block';
      spBlock.innerBlocks = parseDiscourseCookedDepth(balanced.innerHtml, depth + 1);
      if (spBlock.innerBlocks.length > 0) {
        out.push(spBlock);
      }
    } else if ((tagName === 'div' || tagName === 'aside') && (
      hasClassToken(fullOpenTag, 'markdown-alert') ||
      hasClassToken(fullOpenTag, 'admonition') ||
      hasClassToken(fullOpenTag, 'linuxdo-lottery') ||
      readAttr(fullOpenTag, 'data-wrap').toLowerCase() === 'lottery'
    )) {
      const cn: RichBlockNode = new RichBlockNode();
      cn.kind = 'callout';
      const isLottery: boolean = hasClassToken(fullOpenTag, 'linuxdo-lottery') || readAttr(fullOpenTag, 'data-wrap').toLowerCase() === 'lottery';
      if (isLottery) {
        cn.calloutKind = 'LOTTERY';
      } else if (hasClassSubstring(fullOpenTag, 'caution') || hasClassSubstring(fullOpenTag, 'danger') || hasClassSubstring(fullOpenTag, 'error')) {
        cn.calloutKind = 'CAUTION';
      } else if (hasClassSubstring(fullOpenTag, 'warning')) {
        cn.calloutKind = 'WARNING';
      } else if (hasClassSubstring(fullOpenTag, 'important')) {
        cn.calloutKind = 'IMPORTANT';
      } else if (hasClassSubstring(fullOpenTag, 'tip') || hasClassSubstring(fullOpenTag, 'success')) {
        cn.calloutKind = 'TIP';
      } else if (hasClassSubstring(fullOpenTag, 'quote')) {
        cn.calloutKind = 'QUOTE';
      } else {
        cn.calloutKind = 'NOTE';
      }
      const attrTitle: string = readAttr(fullOpenTag, 'data-callout-title').trim();
      const titleTagM: RegExpExecArray | null = /<(p|div)\b[^>]*class="[^"]*(?:markdown-alert-title|admonition-title|lottery-title)[^"]*"[^>]*>([\s\S]*?)<\/\1>/i.exec(balanced.innerHtml);
      cn.calloutTitle = attrTitle.length > 0
        ? attrTitle
        : (titleTagM !== null ? stripHtmlToPlainText(titleTagM[2] ?? '', false) : defaultCalloutTitle(cn.calloutKind));
      cn.calloutCollapsible = readAttr(fullOpenTag, 'data-callout-collapsible').toLowerCase() === 'true';
      cn.calloutDefaultExpanded = readAttr(fullOpenTag, 'data-callout-expanded').toLowerCase() !== 'false';
      const bodyHtml: string = titleTagM !== null
        ? balanced.innerHtml.slice(0, titleTagM.index) + balanced.innerHtml.slice(titleTagM.index + titleTagM[0].length)
        : balanced.innerHtml;
      cn.innerBlocks = parseDiscourseCookedDepth(bodyHtml, depth + 1);
      if (cn.innerBlocks.length === 0) {
        const fbPlain: string = stripHtmlToPlainText(bodyHtml, true);
        if (fbPlain.length > 0) {
          const pn: RichBlockNode = new RichBlockNode();
          pn.kind = 'paragraph';
          pn.spans = [new RichInlineSpan('text', fbPlain)];
          cn.innerBlocks.push(pn);
        }
      }
      out.push(cn);
    } else if (tagName === 'aside' && hasClassToken(fullOpenTag, 'onebox')) {
      out.push(parseOneboxBlock(balanced.fullHtml));
    } else if (tagName === 'aside' && hasClassToken(fullOpenTag, 'quote')) {
      const qn: RichBlockNode = new RichBlockNode();
      qn.kind = 'quote';
      qn.quoteUser = readAttr(fullOpenTag, 'data-username');
      qn.quotePostNumber = parseIntAttr(fullOpenTag, 'data-post');
      qn.quoteTopicId = parseIntAttr(fullOpenTag, 'data-topic');
      const dataFull: string = readAttr(fullOpenTag, 'data-full').trim().toLowerCase();
      if (dataFull === 'true') {
        qn.quoteIsFull = true;
      } else if (dataFull === 'false' || hasClassToken(fullOpenTag, 'quote-modified')) {
        qn.quoteIsFull = false;
      } else if (qn.quoteTopicId > 0 && qn.quotePostNumber > 0) {
        qn.quoteIsFull = false;
      } else {
        qn.quoteIsFull = true;
      }
      const titleOpenM: RegExpExecArray | null = /<div\b[^>]*class="[^"]*\btitle\b[^"]*"[^>]*>/i.exec(balanced.innerHtml);
      let titleBal: BalancedBlockMatch | null = null;
      if (titleOpenM !== null) {
        titleBal = findMatchingCloseTag(
          balanced.innerHtml,
          'div',
          titleOpenM.index,
          titleOpenM.index + titleOpenM[0].length
        );
        const titleInner: string = titleBal.innerHtml;
        const avaM: RegExpExecArray | null = /<img\b[^>]*src="([^"]+)"/i.exec(titleInner);
        if (avaM !== null) {
          qn.quoteAvatar = normalizeAbsoluteLinuxDoUrl(decodeHtmlEntities(avaM[1] ?? ''));
        }
        const aM: RegExpExecArray | null = /<a\b[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/i.exec(titleInner);
        if (aM !== null) {
          qn.quoteTitleUrl = resolveLinkUrlPreservingSpecial(decodeHtmlEntities(aM[1] ?? ''));
          qn.quoteTitle = stripHtmlToPlainText(aM[2] ?? '', false).trim();
        }
        if (qn.quoteTitle.length === 0) {
          qn.quoteTitle = stripHtmlToPlainText(titleInner, false).replace(/:$/, '').trim();
        }
      }
      const bqOpenM: RegExpExecArray | null = /<blockquote\b[^>]*>/i.exec(balanced.innerHtml);
      let bodyHtml: string = balanced.innerHtml;
      if (bqOpenM !== null) {
        const bqBal: BalancedBlockMatch = findMatchingCloseTag(balanced.innerHtml, 'blockquote', bqOpenM.index, bqOpenM.index + bqOpenM[0].length);
        bodyHtml = bqBal.innerHtml;
      } else if (titleBal !== null) {
        bodyHtml = balanced.innerHtml.slice(titleBal.endIndex);
      }
      qn.innerBlocks = parseDiscourseCookedDepth(bodyHtml, depth + 1);
      out.push(qn);
    } else if (tagName === 'blockquote') {
      const obsidian: RichBlockNode | null = tryParseObsidianCalloutHtml(balanced.innerHtml, depth);
      if (obsidian !== null) {
        out.push(obsidian);
      } else {
        const qn: RichBlockNode = new RichBlockNode();
        qn.kind = 'quote';
        qn.quoteUser = readAttr(fullOpenTag, 'data-username');
        qn.quotePostNumber = parseIntAttr(fullOpenTag, 'data-post');
        qn.quoteTopicId = parseIntAttr(fullOpenTag, 'data-topic');
        qn.innerBlocks = parseDiscourseCookedDepth(balanced.innerHtml, depth + 1);
        out.push(qn);
      }
    } else if (tagName === 'pre') {
      const cn: RichBlockNode = new RichBlockNode();
      cn.kind = 'code';
      const langM: RegExpExecArray | null = /class="[^"]*(?:lang|language)-([a-zA-Z0-9_+-]+)/i.exec(balanced.fullHtml);
      cn.lang = langM !== null ? (langM[1] ?? 'text').toLowerCase() : 'text';
      cn.text = decodeHtmlEntities(balanced.innerHtml.replace(/<[^>]+>/g, '')).replace(/\n+$/, '');
      if (cn.text.trim().length > 0) {
        out.push(cn);
      }
    } else if (tagName === 'details') {
      const dn: RichBlockNode = new RichBlockNode();
      dn.kind = 'details';
      const sumM: RegExpExecArray | null = /<summary\b[^>]*>([\s\S]*?)<\/summary>/i.exec(balanced.innerHtml);
      dn.summaryTitle = sumM !== null ? stripHtmlToPlainText(sumM[1] ?? '', false) : '展开内容';
      const restHtml: string = sumM !== null ? balanced.innerHtml.slice(sumM.index + sumM[0].length) : balanced.innerHtml;
      dn.innerBlocks = parseDiscourseCookedDepth(restHtml, depth + 1);
      out.push(dn);
    } else if (tagName === 'table') {
      const tn: RichBlockNode = parseTableBlock(balanced.innerHtml);
      if (tn.tableHeaders.length > 0 || tn.tableRows.length > 0) {
        out.push(tn);
      }
    } else if (tagName === 'ul' || tagName === 'ol') {
      const ln: RichBlockNode = new RichBlockNode();
      ln.kind = 'list';
      ln.ordered = tagName === 'ol';
      ln.listStart = Math.max(1, parseIntAttr(fullOpenTag, 'start') || 1);
      const liInners: string[] = extractTopLevelLiInnerList(balanced.innerHtml);
      for (let liIdx = 0; liIdx < liInners.length; liIdx++) {
        const itemSpans: RichInlineSpan[] = parseInlineHtml(liInners[liIdx]);
        if (itemSpans.length > 0) {
          ln.listItems.push(itemSpans);
        }
      }
      if (ln.listItems.length > 0) {
        out.push(ln);
      }
    } else if (/^h[1-6]$/.test(tagName)) {
      const hn: RichBlockNode = new RichBlockNode();
      hn.kind = 'heading';
      hn.level = Number(tagName.charAt(1)) || 2;
      hn.spans = parseInlineHtml(balanced.innerHtml);
      hn.text = stripHtmlToPlainText(balanced.innerHtml, false);
      if (hn.text.length > 0 || hn.spans.length > 0) {
        out.push(hn);
      }
    } else if (tagName === 'p') {
      if (/<(?:video|audio|iframe)\b|class\s*=\s*(?:"[^"]*\bvideo-placeholder-container\b[^"]*"|'[^']*\bvideo-placeholder-container\b[^']*')/i.test(balanced.innerHtml)) {
        const innerMediaNodes: RichBlockNode[] = parseDiscourseCookedDepth(balanced.innerHtml, depth + 1);
        for (let mi = 0; mi < innerMediaNodes.length; mi++) {
          out.push(innerMediaNodes[mi]);
        }
      } else {
        parseParagraphWithImages(balanced.innerHtml, out);
      }
    } else {
      // Generic container div / section / figure / aside -> parse inner blocks recursively
      const innerNodes: RichBlockNode[] = parseDiscourseCookedDepth(balanced.innerHtml, depth + 1);
      for (let ii = 0; ii < innerNodes.length; ii++) {
        out.push(innerNodes[ii]);
      }
    }

    cursor = balanced.endIndex;
    openTagRe.lastIndex = cursor;
    m = openTagRe.exec(cookedHtml);
  }

  if (cursor < cookedHtml.length) {
    const tailHtml: string = cookedHtml.slice(cursor);
    if (tailHtml.trim().length > 0) {
      parseParagraphWithImages(tailHtml, out);
    }
  }

  return out;
}

export function parseDiscourseCooked(cookedHtml: string): RichBlockNode[] {
  return parseDiscourseCookedDepth(cookedHtml, 0);
}

function collectInlineImageItems(
  spans: RichInlineSpan[],
  seen: Set<string>,
  imgs: RichImageItem[]
): void {
  for (let i = 0; i < spans.length; i++) {
    const sp: RichInlineSpan = spans[i];
    if (sp.kind !== 'image' || sp.url.length === 0) {
      continue;
    }
    const item: RichImageItem = new RichImageItem(
      sp.url,
      sp.imageAlt.length > 0 ? sp.imageAlt : sp.text,
      sp.imageWidth,
      sp.imageHeight,
      sp.imageFullUrl.length > 0 ? sp.imageFullUrl : sp.url,
      sp.linkUrl
    );
    const key: string = item.resolvedFullUrl();
    if (key.length > 0 && !seen.has(key)) {
      seen.add(key);
      imgs.push(item);
    }
  }
}

export function extractAllGalleryImages(blocks: RichBlockNode[]): RichImageItem[] {
  const imgs: RichImageItem[] = [];
  const seen: Set<string> = new Set<string>();
  const walk = (list: RichBlockNode[], depth: number): void => {
    if (depth > 16) {
      return;
    }
    for (let i = 0; i < list.length; i++) {
      const b: RichBlockNode = list[i];
      if (b.kind === 'image_gallery') {
        for (let j = 0; j < b.images.length; j++) {
          const item: RichImageItem = b.images[j];
          const key: string = item.resolvedFullUrl();
          if (key.length > 0 && !seen.has(key)) {
            seen.add(key);
            imgs.push(item);
          }
        }
      }
      if (b.spans.length > 0) {
        collectInlineImageItems(b.spans, seen, imgs);
      }
      for (let li = 0; li < b.listItems.length; li++) {
        collectInlineImageItems(b.listItems[li], seen, imgs);
      }
      for (let hi = 0; hi < b.tableHeaderRich.length; hi++) {
        collectInlineImageItems(b.tableHeaderRich[hi], seen, imgs);
      }
      for (let ri = 0; ri < b.tableRowsRich.length; ri++) {
        const row: Array<RichInlineSpan[]> = b.tableRowsRich[ri];
        for (let ci = 0; ci < row.length; ci++) {
          collectInlineImageItems(row[ci], seen, imgs);
        }
      }
      if (b.innerBlocks.length > 0) {
        walk(b.innerBlocks, depth + 1);
      }
    }
  };
  walk(blocks, 0);
  return imgs;
}

function buildMarkdownImageItem(rawAlt: string, rawDest: string): RichImageItem | null {
  const target: string = rawDest.trim().replace(/^<|>$/g, '');
  if (target.length === 0) {
    return null;
  }
  const pipeIdx: number = rawAlt.indexOf('|');
  const cleanAlt: string = pipeIdx >= 0 ? rawAlt.slice(0, pipeIdx).trim() : rawAlt.trim();
  const metaPart: string = pipeIdx >= 0 ? rawAlt.slice(pipeIdx + 1) : '';
  let w: number = 0;
  let h: number = 0;
  const dimM: RegExpExecArray | null = /(\d+)\s*[x×]\s*(\d+)/i.exec(metaPart);
  if (dimM !== null) {
    w = Number(dimM[1] ?? '0') || 0;
    h = Number(dimM[2] ?? '0') || 0;
  }
  const resolved: string = normalizeAbsoluteLinuxDoUrl(target);
  if (resolved.length === 0) {
    return null;
  }
  return new RichImageItem(resolved, cleanAlt, w, h, resolved);
}

function parseInlineMarkdown(input: string): RichInlineSpan[] {
  const spans: RichInlineSpan[] = [];
  if (input.length === 0) {
    return spans;
  }
  const inlineMdPattern: RegExp =
    /`([^`\n]+)`|\[spoiler\]([\s\S]*?)\[\/spoiler\]|!\[([^\]]*)\]\((<[^>\s]+>|[^)\s]+)\)|\[([^\]]+)\]\((<[^>\s]+>|[^)\s]+)\)|\*\*\*([^*\n]+)\*\*\*|\*\*([^*\n]+)\*\*|__([^_\n]+)__|~~([^~\n]+)~~|\*([^*\n]+)\*|\$([^$\n]+)\$|<(https?:\/\/[^>\s]+)>|(https?:\/\/[^\s<>()]+)|:([a-zA-Z0-9_+-]+(?::t[2-6])?):|(@[a-zA-Z0-9_.-]{1,32})/g;

  let cursor: number = 0;
  let m: RegExpExecArray | null = inlineMdPattern.exec(input);
  while (m !== null) {
    if (m.index > cursor) {
      spans.push(new RichInlineSpan('text', input.slice(cursor, m.index)));
    }
    if (m[1] !== undefined) {
      spans.push(new RichInlineSpan('code', m[1] ?? ''));
    } else if (m[2] !== undefined) {
      const spText: string = (m[2] ?? '').trim();
      if (spText.length > 0) {
        spans.push(new RichInlineSpan('spoiler', spText));
      }
    } else if (m[3] !== undefined && m[4] !== undefined) {
      const mdImg: RichImageItem | null = buildMarkdownImageItem(m[3] ?? '', m[4] ?? '');
      if (mdImg !== null) {
        const imgSpan: RichInlineSpan = new RichInlineSpan('image', mdImg.alt, mdImg.url);
        imgSpan.imageAlt = mdImg.alt;
        imgSpan.imageFullUrl = mdImg.resolvedFullUrl();
        imgSpan.imageWidth = mdImg.width;
        imgSpan.imageHeight = mdImg.height;
        spans.push(imgSpan);
      }
    } else if (m[5] !== undefined && m[6] !== undefined) {
      const label: string = m[5] ?? '';
      const rawDest: string = (m[6] ?? '').trim().replace(/^<|>$/g, '');
      const url: string = resolveLinkUrlPreservingSpecial(rawDest);
      const isMention: boolean = label.startsWith('@') && url.includes('/u/');
      spans.push(new RichInlineSpan(isMention ? 'mention' : 'link', label, url));
    } else if (m[7] !== undefined) {
      const bi: RichInlineSpan = new RichInlineSpan('bold', m[7] ?? '');
      bi.italic = true;
      spans.push(bi);
    } else if (m[8] !== undefined || m[9] !== undefined) {
      spans.push(new RichInlineSpan('bold', (m[8] ?? m[9]) ?? ''));
    } else if (m[10] !== undefined) {
      spans.push(new RichInlineSpan('strike', m[10] ?? ''));
    } else if (m[11] !== undefined) {
      spans.push(new RichInlineSpan('italic', m[11] ?? ''));
    } else if (m[12] !== undefined) {
      spans.push(new RichInlineSpan('code', '$' + (m[12] ?? '') + '$'));
    } else if (m[13] !== undefined || m[14] !== undefined) {
      const rawUrl: string = (m[13] ?? m[14]) ?? '';
      const bareUrl: string = normalizeAbsoluteLinuxDoUrl(rawUrl);
      spans.push(new RichInlineSpan('link', rawUrl, bareUrl));
    } else if (m[15] !== undefined) {
      const code: string = m[15] ?? '';
      const customUrl: string = LinuxDoEmojiCatalog.registeredImageUrl(code);
      const hasUni: boolean = LinuxDoEmojiCatalog.shortcodeToUnicode(code).length > 0;
      const isCustom: boolean = LinuxDoEmojiCatalog.isCustomImageEmoji(code);
      if (customUrl.startsWith('https://') || customUrl.startsWith('http://')) {
        spans.push(new RichInlineSpan('emoji', ':' + code + ':', customUrl));
      } else if (hasUni || isCustom) {
        const resolvedUrl: string = LinuxDoEmojiCatalog.resolveReactionImageUrl(code);
        if (resolvedUrl.length > 0) {
          spans.push(new RichInlineSpan('emoji', ':' + code + ':', resolvedUrl));
        } else if (hasUni) {
          spans.push(new RichInlineSpan('text', LinuxDoEmojiCatalog.shortcodeToUnicode(code)));
        } else {
          spans.push(new RichInlineSpan('text', m[0]));
        }
      } else {
        spans.push(new RichInlineSpan('text', m[0]));
      }
    } else if (m[16] !== undefined) {
      const mentionTok: string = m[16] ?? '';
      const prevChar: string = m.index > 0 ? input.charAt(m.index - 1) : '';
      const validBoundary: boolean = m.index === 0 || /[\s(（\[>:：]/.test(prevChar);
      const uname: string = mentionTok.slice(1);
      if (validBoundary && uname.length > 0) {
        spans.push(new RichInlineSpan('mention', mentionTok, 'https://linux.do/u/' + encodeURIComponent(uname)));
      } else {
        spans.push(new RichInlineSpan('text', mentionTok));
      }
    }
    cursor = m.index + m[0].length;
    if (inlineMdPattern.lastIndex === m.index) {
      inlineMdPattern.lastIndex += 1;
    }
    m = inlineMdPattern.exec(input);
  }
  if (cursor < input.length) {
    spans.push(new RichInlineSpan('text', input.slice(cursor)));
  }
  return spans;
}

function parseMarkdownImageLine(trimmed: string): RichImageItem | null {
  const imgM: RegExpExecArray | null = /^!\[([^\]]*)\]\(([^)]+)\)$/.exec(trimmed);
  if (imgM === null) {
    return null;
  }
  return buildMarkdownImageItem(imgM[1] ?? '', imgM[2] ?? '');
}

function splitMarkdownTableRow(line: string): string[] {
  let clean: string = line.trim();
  if (clean.startsWith('|')) {
    clean = clean.slice(1);
  }
  if (clean.endsWith('|') && !clean.endsWith('\\|')) {
    clean = clean.slice(0, clean.length - 1);
  }
  const out: string[] = [];
  let buf: string = '';
  let bracketDepth: number = 0;
  let inCode: boolean = false;
  for (let i = 0; i < clean.length; i++) {
    const ch: string = clean.charAt(i);
    if (ch === '\\' && i + 1 < clean.length) {
      const nextCh: string = clean.charAt(i + 1);
      if (nextCh === '|') {
        buf += '|';
        i += 1;
        continue;
      }
      buf += ch;
      continue;
    }
    if (ch === '`') {
      inCode = !inCode;
      buf += ch;
      continue;
    }
    if (!inCode) {
      if (ch === '[') {
        bracketDepth += 1;
      } else if (ch === ']' && bracketDepth > 0) {
        bracketDepth -= 1;
      } else if (ch === '|' && bracketDepth === 0) {
        out.push(buf.trim());
        buf = '';
        continue;
      }
    }
    buf += ch;
  }
  out.push(buf.trim());
  return out;
}

function isMarkdownTableSeparator(line: string): boolean {
  return /^\|?\s*:?-{2,}:?(?:\s*\|\s*:?-{2,}:?)*\s*\|?$/.test(line.trim());
}

function isMarkdownDivider(trimmed: string): boolean {
  return /^(-{3,}|\*{3,}|_{3,})$/.test(trimmed);
}

function isBlockStartLine(trimmed: string, nextTrimmed: string): boolean {
  if (trimmed.length === 0) {
    return true;
  }
  if (trimmed.startsWith('```') || trimmed.startsWith('$$') || trimmed.startsWith('>')) {
    return true;
  }
  if (/^#{1,6}\s+/.test(trimmed) || isMarkdownDivider(trimmed)) {
    return true;
  }
  if (/^\[(quote|details|spoiler)\b/i.test(trimmed)) {
    return true;
  }
  if (/^[-*+]\s+/.test(trimmed) || /^\d+[.)]\s+/.test(trimmed)) {
    return true;
  }
  if (/^!\[[^\]]*\]\([^)]+\)$/.test(trimmed)) {
    return true;
  }
  if (trimmed.includes('|') && isMarkdownTableSeparator(nextTrimmed)) {
    return true;
  }
  return false;
}

export function parseMarkdownToRichBlocks(markdown: string): RichBlockNode[] {
  return parseMarkdownToRichBlocksDepth(markdown, 0);
}

function parseMarkdownToRichBlocksDepth(markdown: string, mdDepth: number): RichBlockNode[] {
  const out: RichBlockNode[] = [];
  if (!markdown || markdown.trim().length === 0) {
    return out;
  }
  if (mdDepth > 16) {
    const pn: RichBlockNode = new RichBlockNode();
    pn.kind = 'paragraph';
    pn.spans = [new RichInlineSpan('text', markdown.trim())];
    out.push(pn);
    return out;
  }
  const lines: string[] = markdown.replace(/\r\n/g, '\n').split('\n');
  let i: number = 0;

  while (i < lines.length) {
    const line: string = lines[i];
    const trimmed: string = line.trim();
    if (trimmed.length === 0) {
      i += 1;
      continue;
    }

    if (trimmed.startsWith('```')) {
      const lang: string = trimmed.slice(3).trim() || 'text';
      const codeLines: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.push(lines[i]);
        i += 1;
      }
      if (i < lines.length) {
        i += 1;
      }
      const cn: RichBlockNode = new RichBlockNode();
      cn.kind = (lang.toLowerCase() === 'math' || lang.toLowerCase() === 'latex' || lang.toLowerCase() === 'tex') ? 'math' : 'code';
      cn.lang = lang;
      cn.text = codeLines.join('\n');
      out.push(cn);
      continue;
    }

    if (trimmed === '$$' || (trimmed.startsWith('$$') && trimmed.endsWith('$$') && trimmed.length > 4)) {
      const mn: RichBlockNode = new RichBlockNode();
      mn.kind = 'math';
      mn.lang = 'latex';
      if (trimmed.startsWith('$$') && trimmed.endsWith('$$') && trimmed.length > 4) {
        mn.text = trimmed;
        i += 1;
      } else {
        const mLines: string[] = ['$$'];
        i += 1;
        while (i < lines.length && lines[i].trim() !== '$$') {
          mLines.push(lines[i]);
          i += 1;
        }
        mLines.push('$$');
        if (i < lines.length) {
          i += 1;
        }
        mn.text = mLines.join('\n');
      }
      out.push(mn);
      continue;
    }

    const quoteStartM: RegExpExecArray | null = /^\[quote(?:=(?:"([^"]*)"|'([^']*)'|([^\]]*)))?\]\s*(.*)$/i.exec(trimmed);
    if (quoteStartM !== null) {
      const meta: string = (quoteStartM[1] ?? quoteStartM[2] ?? quoteStartM[3] ?? '').trim();
      const firstTrailing: string = (quoteStartM[4] ?? '').trim();
      const innerLines: string[] = [];
      let depth: number = 1;
      if (firstTrailing.length > 0) {
        if (/\[\/quote\]/i.test(firstTrailing)) {
          innerLines.push(firstTrailing.replace(/\[\/quote\]/gi, '').trim());
          depth = 0;
        } else {
          innerLines.push(firstTrailing);
        }
      }
      i += 1;
      while (i < lines.length && depth > 0) {
        const cur: string = lines[i];
        const curTrim: string = cur.trim();
        if (/^\[quote\b/i.test(curTrim)) {
          depth += 1;
        } else if (/^\[\/quote\]$/i.test(curTrim)) {
          depth -= 1;
          if (depth === 0) {
            i += 1;
            break;
          }
        }
        if (curTrim.toLowerCase().endsWith('[/quote]') && depth === 1) {
          innerLines.push(cur.replace(/\[\/quote\]\s*$/i, ''));
          depth = 0;
          i += 1;
          break;
        }
        innerLines.push(cur);
        i += 1;
      }
      const qn: RichBlockNode = new RichBlockNode();
      qn.kind = 'quote';
      const postM: RegExpExecArray | null = /\bpost\s*:\s*(\d+)/i.exec(meta);
      const topicM: RegExpExecArray | null = /\btopic\s*:\s*(\d+)/i.exec(meta);
      const userM: RegExpExecArray | null = /^([^,\s]+)/.exec(meta);
      qn.quoteUser = userM !== null ? (userM[1] ?? '') : '';
      qn.quotePostNumber = postM !== null ? (Number(postM[1] ?? '0') || 0) : 0;
      qn.quoteTopicId = topicM !== null ? (Number(topicM[1] ?? '0') || 0) : 0;
      qn.innerBlocks = parseMarkdownToRichBlocksDepth(innerLines.join('\n'), mdDepth + 1);
      out.push(qn);
      continue;
    }

    const detailsStartM: RegExpExecArray | null = /^\[details(?:=(?:"([^"]*)"|'([^']*)'|([^\]]*)))?\]\s*(.*)$/i.exec(trimmed);
    if (detailsStartM !== null) {
      const title: string = (detailsStartM[1] ?? detailsStartM[2] ?? detailsStartM[3] ?? '展开内容').trim();
      const firstTrailing: string = (detailsStartM[4] ?? '').trim();
      const innerLines: string[] = [];
      let closed: boolean = false;
      if (firstTrailing.length > 0) {
        if (/\[\/details\]/i.test(firstTrailing)) {
          innerLines.push(firstTrailing.replace(/\[\/details\]/gi, '').trim());
          closed = true;
        } else {
          innerLines.push(firstTrailing);
        }
      }
      i += 1;
      while (i < lines.length && !closed) {
        const curTrim: string = lines[i].trim();
        if (/^\[\/details\]$/i.test(curTrim)) {
          i += 1;
          closed = true;
          break;
        }
        innerLines.push(lines[i]);
        i += 1;
      }
      const dn: RichBlockNode = new RichBlockNode();
      dn.kind = 'details';
      dn.summaryTitle = title.length > 0 ? title : '展开内容';
      dn.innerBlocks = parseMarkdownToRichBlocksDepth(innerLines.join('\n'), mdDepth + 1);
      out.push(dn);
      continue;
    }

    const spoilerSingleM: RegExpExecArray | null = /^\[spoiler\]([\s\S]*)\[\/spoiler\]$/i.exec(trimmed);
    if (spoilerSingleM !== null) {
      const pn: RichBlockNode = new RichBlockNode();
      pn.kind = 'paragraph';
      pn.spans = [new RichInlineSpan('spoiler', (spoilerSingleM[1] ?? '').trim())];
      out.push(pn);
      i += 1;
      continue;
    }

    const spoilerOpenM: RegExpExecArray | null = /^\[spoiler\]\s*(.*)$/i.exec(trimmed);
    if (spoilerOpenM !== null) {
      const spLines: string[] = [];
      const trailing: string = (spoilerOpenM[1] ?? '').trim();
      if (trailing.length > 0) {
        spLines.push(trailing);
      }
      i += 1;
      while (i < lines.length) {
        const curTrim: string = lines[i].trim();
        if (/^\[\/spoiler\]$/i.test(curTrim)) {
          i += 1;
          break;
        }
        if (curTrim.toLowerCase().endsWith('[/spoiler]')) {
          spLines.push(lines[i].replace(/\[\/spoiler\]\s*$/i, ''));
          i += 1;
          break;
        }
        spLines.push(lines[i]);
        i += 1;
      }
      const spBlock: RichBlockNode = new RichBlockNode();
      spBlock.kind = 'spoiler_block';
      spBlock.innerBlocks = parseMarkdownToRichBlocksDepth(spLines.join('\n'), mdDepth + 1);
      if (spBlock.innerBlocks.length > 0) {
        out.push(spBlock);
      }
      continue;
    }

    if (/^#{1,6}\s+/.test(trimmed)) {
      const hm: RegExpExecArray | null = /^(#{1,6})\s+(.*)$/.exec(trimmed);
      const hn: RichBlockNode = new RichBlockNode();
      hn.kind = 'heading';
      hn.level = hm !== null ? (hm[1] ?? '##').length : 2;
      hn.text = hm !== null ? (hm[2] ?? '') : trimmed;
      hn.spans = parseInlineMarkdown(hn.text);
      out.push(hn);
      i += 1;
      continue;
    }

    if (trimmed.startsWith('>')) {
      const qLines: string[] = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        qLines.push(lines[i].trim().replace(/^>\s?/, ''));
        i += 1;
      }
      const calloutM: RegExpExecArray | null =
        qLines.length > 0
          ? /^\[!(note|info|todo|tip|hint|important|success|check|done|warning|caution|attention|danger|error|failure|fail|bug|example|quote|cite|abstract|summary|tldr|question|help|faq)\]([+-])?(?:\s+(.*))?$/i.exec(qLines[0].trim())
          : null;
      if (calloutM !== null) {
        const cn: RichBlockNode = new RichBlockNode();
        cn.kind = 'callout';
        cn.calloutKind = mapObsidianCalloutKind(calloutM[1] ?? 'note');
        const foldFlag: string = calloutM[2] ?? '';
        cn.calloutCollapsible = foldFlag === '+' || foldFlag === '-';
        cn.calloutDefaultExpanded = foldFlag !== '-';
        const customTitle: string = (calloutM[3] ?? '').trim();
        cn.calloutTitle = customTitle.length > 0 ? customTitle : defaultCalloutTitle(cn.calloutKind);
        const bodyMd: string = qLines.slice(1).join('\n').trim();
        cn.innerBlocks = bodyMd.length > 0 ? parseMarkdownToRichBlocksDepth(bodyMd, mdDepth + 1) : [];
        out.push(cn);
      } else {
        const qn: RichBlockNode = new RichBlockNode();
        qn.kind = 'quote';
        qn.innerBlocks = parseMarkdownToRichBlocksDepth(qLines.join('\n'), mdDepth + 1);
        out.push(qn);
      }
      continue;
    }

    if (isMarkdownDivider(trimmed)) {
      const dn: RichBlockNode = new RichBlockNode();
      dn.kind = 'divider';
      out.push(dn);
      i += 1;
      continue;
    }

    const imgItem: RichImageItem | null = parseMarkdownImageLine(trimmed);
    if (imgItem !== null) {
      appendOrMergeImage(out, imgItem);
      i += 1;
      continue;
    }

    if (trimmed.includes('|') && i + 1 < lines.length && isMarkdownTableSeparator(lines[i + 1])) {
      const tn: RichBlockNode = new RichBlockNode();
      tn.kind = 'table';
      tn.tableHeaders = splitMarkdownTableRow(trimmed);
      for (let hi = 0; hi < tn.tableHeaders.length; hi++) {
        tn.tableHeaderRich.push(parseInlineMarkdown(tn.tableHeaders[hi]));
      }
      i += 2;
      while (i < lines.length && lines[i].trim().length > 0 && lines[i].trim().includes('|')) {
        const rowCells: string[] = splitMarkdownTableRow(lines[i]);
        tn.tableRows.push(rowCells);
        const richRow: Array<RichInlineSpan[]> = [];
        for (let ci = 0; ci < rowCells.length; ci++) {
          richRow.push(parseInlineMarkdown(rowCells[ci]));
        }
        tn.tableRowsRich.push(richRow);
        i += 1;
      }
      out.push(tn);
      continue;
    }

    const ulMatch: RegExpExecArray | null = /^[-*+]\s+(.*)$/.exec(trimmed);
    if (ulMatch !== null) {
      const ln: RichBlockNode = new RichBlockNode();
      ln.kind = 'list';
      ln.ordered = false;
      while (i < lines.length) {
        const liMatch: RegExpExecArray | null = /^[-*+]\s+(.*)$/.exec(lines[i].trim());
        if (liMatch === null) {
          break;
        }
        let body: string = liMatch[1] ?? '';
        if (/^\[x\]\s+/i.test(body)) {
          body = '☑️ ' + body.slice(4);
        } else if (/^\[ \]\s+/.test(body)) {
          body = '⬜ ' + body.slice(4);
        }
        ln.listItems.push(parseInlineMarkdown(body));
        i += 1;
      }
      out.push(ln);
      continue;
    }

    const olMatch: RegExpExecArray | null = /^(\d+)[.)]\s+(.*)$/.exec(trimmed);
    if (olMatch !== null) {
      const ln: RichBlockNode = new RichBlockNode();
      ln.kind = 'list';
      ln.ordered = true;
      ln.listStart = Math.max(1, Number(olMatch[1] ?? '1') || 1);
      while (i < lines.length) {
        const liMatch: RegExpExecArray | null = /^\d+[.)]\s+(.*)$/.exec(lines[i].trim());
        if (liMatch === null) {
          break;
        }
        ln.listItems.push(parseInlineMarkdown(liMatch[1] ?? ''));
        i += 1;
      }
      out.push(ln);
      continue;
    }

    const pLines: string[] = [trimmed];
    i += 1;
    while (i < lines.length) {
      const nextT: string = lines[i].trim();
      const afterT: string = i + 1 < lines.length ? lines[i + 1].trim() : '';
      if (isBlockStartLine(nextT, afterT)) {
        break;
      }
      pLines.push(nextT);
      i += 1;
    }
    const pn: RichBlockNode = new RichBlockNode();
    pn.kind = 'paragraph';
    pn.spans = parseInlineMarkdown(pLines.join('\n'));
    out.push(pn);
  }
  return out;
}

export class DisplayRichSpan {
  kind: RichInlineSpanKind;
  text: string;
  url: string;
  matched: boolean;
  bold: boolean;
  italic: boolean;
  strike: boolean;
  underline: boolean;
  code: boolean;
  largeEmoji: boolean;
  colorHex: string;
  bgColorHex: string;
  spoilerKey: string;
  spoilerRevealed: boolean;
  emojiUri: string;
  emojiFallback: string;
  headingLevel: number;
  mutedSecondary: boolean;

  constructor(
    kind: RichInlineSpanKind,
    text: string,
    url: string,
    matched: boolean,
    bold: boolean = false,
    italic: boolean = false,
    strike: boolean = false,
    underline: boolean = false,
    code: boolean = false,
    largeEmoji: boolean = false,
    colorHex: string = '',
    bgColorHex: string = '',
    spoilerKey: string = '',
    spoilerRevealed: boolean = false,
    emojiUri: string = '',
    emojiFallback: string = '',
    headingLevel: number = 0,
    mutedSecondary: boolean = false
  ) {
    this.kind = kind;
    this.text = text;
    this.url = url;
    this.matched = matched;
    this.bold = bold;
    this.italic = italic;
    this.strike = strike;
    this.underline = underline;
    this.code = code;
    this.largeEmoji = largeEmoji;
    this.colorHex = colorHex;
    this.bgColorHex = bgColorHex;
    this.spoilerKey = spoilerKey;
    this.spoilerRevealed = spoilerRevealed;
    this.emojiUri = emojiUri;
    this.emojiFallback = emojiFallback;
    this.headingLevel = headingLevel;
    this.mutedSecondary = mutedSecondary;
  }
}

export class StandaloneSpecialLink {
  url: string;
  spec: ForumSpecialEmbedSpec;

  constructor(url: string, spec: ForumSpecialEmbedSpec) {
    this.url = url;
    this.spec = spec;
  }
}

export function extractStandaloneSpecialLink(spans: RichInlineSpan[]): StandaloneSpecialLink | null {
  let firstHref: string = '';
  let combinedText: string = '';
  let count: number = 0;
  for (let i = 0; i < spans.length; i++) {
    const sp: RichInlineSpan = spans[i];
    if (sp.kind === 'emoji' || sp.kind === 'spoiler') {
      return null;
    }
    if (sp.text.trim().length === 0) {
      continue;
    }
    const href: string = sp.url.trim();
    if (href.length === 0) {
      return null;
    }
    if (firstHref.length === 0) {
      firstHref = href;
    } else if (href !== firstHref) {
      return null;
    }
    combinedText += sp.text;
    count += 1;
  }
  if (count === 0 || firstHref.length === 0) {
    return null;
  }
  const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(firstHref, false, combinedText.trim());
  if (spec === null) {
    return null;
  }
  return new StandaloneSpecialLink(firstHref, spec);
}

function hasInlineImageSpanInList(spans: RichInlineSpan[]): boolean {
  for (let i = 0; i < spans.length; i++) {
    if (spans[i].kind === 'image' && spans[i].url.length > 0) {
      return true;
    }
  }
  return false;
}

function estimateSpansCharCount(spans: RichInlineSpan[]): number {
  let total: number = 0;
  for (let i = 0; i < spans.length; i++) {
    total += spans[i].kind === 'emoji' ? 2 : spans[i].text.length;
  }
  return total;
}

function estimateSelectableBlockChars(block: RichBlockNode): number {
  if (block.kind === 'list') {
    let sum: number = 0;
    for (let i = 0; i < block.listItems.length; i++) {
      sum += 4 + estimateSpansCharCount(block.listItems[i]);
    }
    return sum;
  }
  if (block.spans.length > 0) {
    return estimateSpansCharCount(block.spans);
  }
  return block.text.length;
}

function cloneInlineSpanForHeading(src: RichInlineSpan, level: number): RichInlineSpan {
  const cp: RichInlineSpan = new RichInlineSpan(src.kind, src.text, src.url);
  cp.bold = true;
  cp.italic = src.italic;
  cp.strike = src.strike;
  cp.underline = src.underline;
  cp.code = src.code;
  cp.largeEmoji = src.largeEmoji;
  cp.colorHex = src.colorHex;
  cp.bgColorHex = src.bgColorHex;
  cp.headingLevel = Math.max(1, Math.min(3, level));
  cp.mutedSecondary = src.mutedSecondary;
  return cp;
}

export function isBlockEligibleForContinuousSelection(block: RichBlockNode, inQuote: boolean = false): boolean {
  if (block.kind === 'paragraph') {
    if (block.spans.length === 0 || hasInlineImageSpanInList(block.spans)) {
      return false;
    }
    if (!inQuote && extractStandaloneSpecialLink(block.spans) !== null) {
      return false;
    }
    return true;
  }
  if (block.kind === 'heading') {
    if (hasInlineImageSpanInList(block.spans)) {
      return false;
    }
    return block.spans.length > 0 || block.text.trim().length > 0;
  }
  if (block.kind === 'list') {
    if (block.listItems.length === 0) {
      return false;
    }
    for (let i = 0; i < block.listItems.length; i++) {
      if (hasInlineImageSpanInList(block.listItems[i])) {
        return false;
      }
    }
    return true;
  }
  return false;
}

export class RichSelectableRun {
  readonly isMergedText: boolean;
  readonly mergedSpans: RichInlineSpan[];
  readonly singleBlock: RichBlockNode | null;
  readonly firstBlockIndex: number;
  readonly blockCount: number;

  constructor(
    isMergedText: boolean,
    mergedSpans: RichInlineSpan[],
    singleBlock: RichBlockNode | null,
    firstBlockIndex: number,
    blockCount: number
  ) {
    this.isMergedText = isMergedText;
    this.mergedSpans = mergedSpans;
    this.singleBlock = singleBlock;
    this.firstBlockIndex = firstBlockIndex;
    this.blockCount = blockCount;
  }
}

export function groupBlocksForContinuousSelection(
  blocks: RichBlockNode[],
  inQuote: boolean = false,
  maxMergedBlocks: number = 10,
  maxMergedChars: number = 1600
): RichSelectableRun[] {
  const runs: RichSelectableRun[] = [];
  let i: number = 0;
  while (i < blocks.length) {
    const first: RichBlockNode = blocks[i];
    if (!isBlockEligibleForContinuousSelection(first, inQuote)) {
      runs.push(new RichSelectableRun(false, [], first, i, 1));
      i += 1;
      continue;
    }
    let end: number = i + 1;
    let charBudget: number = estimateSelectableBlockChars(first);
    while (
      end < blocks.length &&
      (end - i) < maxMergedBlocks &&
      isBlockEligibleForContinuousSelection(blocks[end], inQuote)
    ) {
      const nextChars: number = estimateSelectableBlockChars(blocks[end]);
      if (charBudget > 0 && (charBudget + 2 + nextChars) > maxMergedChars) {
        break;
      }
      charBudget += 2 + nextChars;
      end += 1;
    }
    const count: number = end - i;
    const singleMultiItemList: boolean = count === 1 && first.kind === 'list' && first.listItems.length >= 2;
    if (count < 2 && !singleMultiItemList) {
      runs.push(new RichSelectableRun(false, [], first, i, 1));
      i += 1;
      continue;
    }
    const merged: RichInlineSpan[] = [];
    for (let k = i; k < end; k++) {
      if (k > i) {
        merged.push(new RichInlineSpan('text', '\n\n'));
      }
      const blk: RichBlockNode = blocks[k];
      if (blk.kind === 'heading') {
        const lvl: number = blk.level > 0 ? blk.level : 2;
        if (blk.spans.length > 0) {
          for (let s = 0; s < blk.spans.length; s++) {
            merged.push(cloneInlineSpanForHeading(blk.spans[s], lvl));
          }
        } else if (blk.text.length > 0) {
          const hSpan: RichInlineSpan = new RichInlineSpan('bold', blk.text);
          hSpan.headingLevel = Math.max(1, Math.min(3, lvl));
          merged.push(hSpan);
        }
      } else if (blk.kind === 'list') {
        for (let li = 0; li < blk.listItems.length; li++) {
          if (li > 0) {
            merged.push(new RichInlineSpan('text', '\n'));
          }
          const prefixText: string = blk.ordered
            ? ((blk.listStart + li).toString() + '. ')
            : '• ';
          const prefixSpan: RichInlineSpan = new RichInlineSpan('text', prefixText);
          prefixSpan.mutedSecondary = true;
          merged.push(prefixSpan);
          const itemSpans: RichInlineSpan[] = blk.listItems[li];
          for (let s = 0; s < itemSpans.length; s++) {
            merged.push(itemSpans[s]);
          }
        }
      } else {
        for (let s = 0; s < blk.spans.length; s++) {
          merged.push(blk.spans[s]);
        }
      }
    }
    runs.push(new RichSelectableRun(true, merged, null, i, count));
    i = end;
  }
  return runs;
}

export function extractSelectedPlainTextFromDisplaySpans(
  displaySpans: DisplayRichSpan[],
  rawStart: number,
  rawEnd: number
): string {
  const selStart: number = Math.max(0, Math.min(rawStart, rawEnd));
  const selEnd: number = Math.max(selStart, Math.max(rawStart, rawEnd));
  if (selEnd <= selStart) {
    return '';
  }
  let cursor: number = 0;
  let out: string = '';
  for (let i = 0; i < displaySpans.length; i++) {
    const sp: DisplayRichSpan = displaySpans[i];
    if (sp.kind === 'emoji' && sp.emojiUri.length > 0) {
      const segStart: number = cursor;
      const segEnd: number = cursor + 1;
      cursor = segEnd;
      if (selEnd > segStart && selStart < segEnd) {
        const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(sp.text);
        if (uni.length > 0) {
          out += uni;
        } else {
          const cleanCode: string = sp.text.replace(/^:+|:+$/g, '').trim();
          out += cleanCode.length > 0 ? (':' + cleanCode + ':') : '';
        }
      }
      continue;
    }
    let rendered: string = sp.text;
    let unrevealedSpoiler: boolean = false;
    if (sp.kind === 'emoji') {
      rendered = sp.emojiFallback;
    } else if (sp.kind === 'spoiler') {
      if (sp.spoilerRevealed) {
        rendered = ' ' + sp.text + ' ';
      } else {
        rendered = ' [剧透内容 · 点击查看] ';
        unrevealedSpoiler = true;
      }
    } else if (sp.kind === 'footnote' || sp.kind === 'code' || sp.code) {
      rendered = ' ' + sp.text + ' ';
    }
    const segStart: number = cursor;
    const segEnd: number = cursor + rendered.length;
    cursor = segEnd;
    if (selEnd <= segStart || selStart >= segEnd) {
      continue;
    }
    if (unrevealedSpoiler) {
      out += '［剧透内容］';
    } else {
      const localStart: number = Math.max(0, selStart - segStart);
      const localEnd: number = Math.min(rendered.length, selEnd - segStart);
      const slice: string = rendered.slice(localStart, localEnd);
      if (sp.kind === 'emoji' && slice === '\u3000') {
        const cleanCode: string = sp.text.replace(/^:+|:+$/g, '').trim();
        out += cleanCode.length > 0 ? (':' + cleanCode + ':') : '';
      } else {
        out += slice;
      }
    }
  }
  return out;
}
