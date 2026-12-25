import { EchImageCache, ImageLoadOutcome, ImageRequest } from '../core/network/EchImageCache';
import { APP_STORAGE_EMOJI_CATALOG_VERSION, LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';

export class TopicTitleSegment {
  text: string = '';
  emojiUrl: string = '';
  emojiAlt: string = '';

  constructor(text: string, emojiUrl: string = '', emojiAlt: string = '') {
    this.text = text;
    this.emojiUrl = emojiUrl;
    this.emojiAlt = emojiAlt;
  }
}

const RE_TITLE_SHORTCODE: RegExp = /:([a-zA-Z0-9_+-]{2,36}(?::t[2-6])?):/g;
const RE_FANCY_IMG: RegExp = /<img\b[^>]*>/gi;
const RE_HTML_TAGS: RegExp = /<[^>]+>/g;
const RE_ATTR_SRC: RegExp = /\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_ALT: RegExp = /\balt\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_TITLE: RegExp = /\btitle\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_CLASS: RegExp = /\bclass\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;

function extractAttr(tag: string, re: RegExp): string {
  const m: RegExpExecArray | null = re.exec(tag);
  if (m === null) {
    return '';
  }
  return (m[1] || m[2] || m[3] || '').trim();
}

function decodeTitleEntities(raw: string): string {
  if (!raw.includes('&')) {
    return raw;
  }
  return raw
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, '\'')
    .replace(/&nbsp;/g, ' ')
    .replace(/&hellip;/g, '…')
    .replace(/&#x([0-9a-fA-F]+);/g, (_full: string, hex: string): string => {
      const cp: number = parseInt(hex, 16);
      return Number.isFinite(cp) && cp > 0 ? String.fromCodePoint(cp) : _full;
    })
    .replace(/&#(\d+);/g, (_full: string, dec: string): string => {
      const cp: number = parseInt(dec, 10);
      return Number.isFinite(cp) && cp > 0 ? String.fromCodePoint(cp) : _full;
    });
}

function normalizeTrustedEmojiUrl(rawUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (/^https:\/\//i.test(trimmed)) {
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return 'https:' + trimmed;
  }
  if (trimmed.startsWith('/')) {
    return 'https://linux.do' + trimmed;
  }
  return '';
}

function appendShortcodeSegments(rawText: string, out: TopicTitleSegment[]): void {
  if (rawText.length === 0) {
    return;
  }
  if (!rawText.includes(':')) {
    out.push(new TopicTitleSegment(rawText));
    return;
  }
  RE_TITLE_SHORTCODE.lastIndex = 0;
  let cursor: number = 0;
  let m: RegExpExecArray | null = RE_TITLE_SHORTCODE.exec(rawText);
  while (m !== null) {
    const startIdx: number = m.index;
    const prevChar: string = startIdx > 0 ? rawText.charAt(startIdx - 1) : '';
    const endIdx: number = startIdx + m[0].length;
    const nextChar: string = endIdx < rawText.length ? rawText.charAt(endIdx) : '';
    const boundaryOk: boolean =
      (prevChar.length === 0 || !/[a-zA-Z0-9:]/.test(prevChar)) &&
      (nextChar.length === 0 || !/[a-zA-Z0-9:]/.test(nextChar));
    if (boundaryOk) {
      if (startIdx > cursor) {
        out.push(new TopicTitleSegment(rawText.substring(cursor, startIdx)));
      }
      const full: string = m[0];
      const code: string = m[1] ?? '';
      const isCustom: boolean = LinuxDoEmojiCatalog.isCustomImageEmoji(code);
      const uni: string = !isCustom ? LinuxDoEmojiCatalog.shortcodeToUnicode(code) : '';
      if (uni.length > 0) {
        out.push(new TopicTitleSegment(uni));
      } else {
        const regUrl: string = LinuxDoEmojiCatalog.registeredImageUrl(code);
        const resolvedUrl: string = regUrl.length > 0
          ? regUrl
          : (isCustom ? LinuxDoEmojiCatalog.resolveReactionImageUrl(code) : '');
        if (resolvedUrl.length > 0) {
          out.push(new TopicTitleSegment(full, resolvedUrl, full));
        } else {
          out.push(new TopicTitleSegment(full));
        }
      }
      cursor = endIdx;
    }
    m = RE_TITLE_SHORTCODE.exec(rawText);
  }
  if (cursor < rawText.length) {
    out.push(new TopicTitleSegment(rawText.substring(cursor)));
  }
}

export function parseTopicTitleSegments(title: string, fancyTitle: string = ''): TopicTitleSegment[] {
  const safeTitle: string = title || '';
  const safeFancy: string = (fancyTitle || '').trim();
  const hasFancyImg: boolean = safeFancy.length > 0 && /<img\b/i.test(safeFancy);
  if (!hasFancyImg) {
    if (!safeTitle.includes(':')) {
      return [new TopicTitleSegment(safeTitle)];
    }
    const out: TopicTitleSegment[] = [];
    appendShortcodeSegments(safeTitle, out);
    return out.length > 0 ? out : [new TopicTitleSegment(safeTitle)];
  }
  const out: TopicTitleSegment[] = [];
  RE_FANCY_IMG.lastIndex = 0;
  let cursor: number = 0;
  let matchedEmoji: boolean = false;
  let m: RegExpExecArray | null = RE_FANCY_IMG.exec(safeFancy);
  while (m !== null) {
    if (m.index > cursor) {
      const chunk: string = decodeTitleEntities(safeFancy.substring(cursor, m.index).replace(RE_HTML_TAGS, ''));
      appendShortcodeSegments(chunk, out);
    }
    const tag: string = m[0];
    const cls: string = extractAttr(tag, RE_ATTR_CLASS).toLowerCase();
    const rawAlt: string = extractAttr(tag, RE_ATTR_ALT);
    const alt: string = decodeTitleEntities(rawAlt.length > 0 ? rawAlt : extractAttr(tag, RE_ATTR_TITLE));
    const isEmoji: boolean = cls.includes('emoji') || (alt.startsWith(':') && alt.endsWith(':') && alt.length >= 3);
    if (isEmoji) {
      matchedEmoji = true;
      const code: string = alt.replace(/^:/, '').replace(/:$/, '');
      const isCustom: boolean = cls.includes('emoji-custom') || LinuxDoEmojiCatalog.isCustomImageEmoji(code);
      const uni: string = !isCustom && code.length > 0 ? LinuxDoEmojiCatalog.shortcodeToUnicode(code) : '';
      if (uni.length > 0) {
        out.push(new TopicTitleSegment(uni));
      } else {
        const src: string = normalizeTrustedEmojiUrl(decodeTitleEntities(extractAttr(tag, RE_ATTR_SRC))) ||
          (code.length > 0 ? LinuxDoEmojiCatalog.resolveReactionImageUrl(code) : '');
        if (src.length > 0) {
          out.push(new TopicTitleSegment(alt.length > 0 ? alt : ' ', src, alt));
        } else if (alt.length > 0) {
          out.push(new TopicTitleSegment(alt));
        }
      }
    }
    cursor = m.index + tag.length;
    m = RE_FANCY_IMG.exec(safeFancy);
  }
  if (cursor < safeFancy.length) {
    const tail: string = decodeTitleEntities(safeFancy.substring(cursor).replace(RE_HTML_TAGS, ''));
    appendShortcodeSegments(tail, out);
  }
  if (!matchedEmoji || out.length === 0) {
    const fallback: TopicTitleSegment[] = [];
    appendShortcodeSegments(safeTitle, fallback);
    return fallback.length > 0 ? fallback : [new TopicTitleSegment(safeTitle)];
  }
  return out;
}

@Component
export struct TopicTitleText {
  @Prop @Watch('rebuildSegments') title: string = '';
  @Prop @Watch('rebuildSegments') fancyTitle: string = '';
  @Prop fontSizeVp: number = 15.5;
  @Prop lineHeightVp: number = 21;
  @Prop fontWeightVal: number | FontWeight = FontWeight.Medium;
  @Prop letterSpacingVp: number = 0;
  @Prop fontColorVal: ResourceColor = '#111827';
  @Prop textOpacity: number = 1;
  @Prop maxLinesVal: number = 2;
  @Prop allowCopy: boolean = false;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) @Watch('rebuildSegments') emojiCatalogVersion: number = 0;
  @State private segments: TopicTitleSegment[] = [];
  @State private hasImages: boolean = false;
  @State private plainTextCache: string = '';
  @State private emojiUris: Map<string, string> = new Map<string, string>();
  @State private emojiLoadTick: number = 0;

  private pendingRequests: Set<ImageRequest> = new Set<ImageRequest>();
  private generation: number = 0;

  aboutToAppear(): void {
    this.rebuildSegments();
  }

  aboutToDisappear(): void {
    this.generation += 1;
    this.cancelRequests();
  }

  private cancelRequests(): void {
    this.pendingRequests.forEach((req: ImageRequest) => {
      req.cancel();
    });
    this.pendingRequests.clear();
  }

  private rebuildSegments(): void {
    this.cancelRequests();
    this.generation += 1;
    const gen: number = this.generation;
    const segs: TopicTitleSegment[] = parseTopicTitleSegments(this.title, this.fancyTitle);
    let anyImg: boolean = false;
    let plain: string = '';
    for (let i: number = 0; i < segs.length; i++) {
      plain += segs[i].text;
      if (segs[i].emojiUrl.length > 0) {
        anyImg = true;
      }
    }
    this.segments = segs;
    this.hasImages = anyImg;
    this.plainTextCache = plain;
    if (!anyImg) {
      return;
    }
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < segs.length; i++) {
      const url: string = segs[i].emojiUrl;
      if (url.length === 0 || this.emojiUris.has(url) || seen.has(url)) {
        continue;
      }
      seen.add(url);
      const ticket: ImageRequest = EchImageCache.request(url);
      this.pendingRequests.add(ticket);
      ticket.result.then((outcome: ImageLoadOutcome) => {
        if (this.generation !== gen || !this.pendingRequests.has(ticket)) {
          return;
        }
        if (outcome.uri.length > 0) {
          this.emojiUris.set(url, outcome.uri);
          this.emojiLoadTick += 1;
        }
      }).catch(() => {
        // Keep alt shortcode text fallback when image fails
      }).finally(() => {
        this.pendingRequests.delete(ticket);
      });
    }
  }

  private emojiSizeVp(): number {
    return Math.max(14, Math.round(this.fontSizeVp * 1.15));
  }

  build() {
    if (!this.hasImages) {
      Text(this.plainTextCache)
        .fontSize(this.fontSizeVp)
        .fontWeight(this.fontWeightVal)
        .lineHeight(this.lineHeightVp)
        .letterSpacing(this.letterSpacingVp)
        .fontColor(this.fontColorVal)
        .opacity(this.textOpacity)
        .maxLines(this.maxLinesVal > 0 ? this.maxLinesVal : 99)
        .textOverflow(this.maxLinesVal > 0 ? { overflow: TextOverflow.Ellipsis } : { overflow: TextOverflow.None })
        .copyOption(this.allowCopy ? CopyOptions.LocalDevice : CopyOptions.None)
    } else {
      Text() {
        ForEach(this.segments, (seg: TopicTitleSegment, idx: number) => {
          if (seg.emojiUrl.length > 0 && this.emojiUris.has(seg.emojiUrl)) {
            ImageSpan(this.emojiUris.get(seg.emojiUrl) ?? '')
              .width(this.emojiSizeVp())
              .height(this.emojiSizeVp())
              .objectFit(ImageFit.Contain)
              .verticalAlign(ImageSpanAlignment.CENTER)
              .margin({ left: 1, right: 1 })
          } else {
            Span(seg.text)
          }
        }, (seg: TopicTitleSegment, idx: number) =>
          idx.toString() + '_' + seg.emojiUrl + '_' + (this.emojiUris.has(seg.emojiUrl) ? '1' : '0') + '_' + this.emojiLoadTick.toString()
        )
      }
      .fontSize(this.fontSizeVp)
      .fontWeight(this.fontWeightVal)
      .lineHeight(this.lineHeightVp)
      .letterSpacing(this.letterSpacingVp)
      .fontColor(this.fontColorVal)
      .opacity(this.textOpacity)
      .maxLines(this.maxLinesVal > 0 ? this.maxLinesVal : 99)
      .textOverflow(this.maxLinesVal > 0 ? { overflow: TextOverflow.Ellipsis } : { overflow: TextOverflow.None })
      .copyOption(this.allowCopy ? CopyOptions.LocalDevice : CopyOptions.None)
    }
  }
}
