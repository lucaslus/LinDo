/**
 * 1:1 对齐 Android `TopicExportEngine.kt` (`LD-025`)：
 * 零限流（Zero-429）本地话题导出引擎：将已加载楼层 `cookedHtml` 转换为 GFM Markdown (`.md`)
 * 或自带 `@media print` 排版样式的独立打印网页 (`.html` · 可直接浏览器/系统打印转存 PDF)。
 * 纯无 `@kit` 依赖模块，支持本地单元测试直接覆盖。
 */
import { decodeHtmlEntities, PostItem, TopicDetail } from '../model/LinuxDoModels';
import {
  parseDiscourseCooked,
  RichBlockNode,
  RichImageItem,
  RichInlineSpan
} from '../render/DiscourseRichParser';
import { LinuxDoEmojiCatalog } from '../site/LinuxDoEmojiCatalog';

export type TopicExportScopeKey = 'first_post_only' | 'loaded_op_posts' | 'all_loaded_posts';
export type TopicExportFormatKey = 'markdown' | 'html';

export class TopicExportScopeSpec {
  readonly key: TopicExportScopeKey;
  readonly label: string;
  readonly subtitle: string;

  constructor(key: TopicExportScopeKey, label: string, subtitle: string) {
    this.key = key;
    this.label = label;
    this.subtitle = subtitle;
  }
}

export class TopicExportFormatSpec {
  readonly key: TopicExportFormatKey;
  readonly label: string;
  readonly ext: string;

  constructor(key: TopicExportFormatKey, label: string, ext: string) {
    this.key = key;
    this.label = label;
    this.ext = ext;
  }
}

export const TOPIC_EXPORT_SCOPES: TopicExportScopeSpec[] = [
  new TopicExportScopeSpec('first_post_only', '仅主帖 (#1)', '仅导出 #1 楼主正文'),
  new TopicExportScopeSpec('loaded_op_posts', '当前已加载的楼主楼层', '导出已加载楼层中楼主的全部发言'),
  new TopicExportScopeSpec('all_loaded_posts', '当前已加载的全部楼层', '导出当前内存中已加载的全部楼层（零后台抓取）')
];

export const TOPIC_EXPORT_FORMATS: TopicExportFormatSpec[] = [
  new TopicExportFormatSpec('markdown', 'Markdown (.md)', 'md'),
  new TopicExportFormatSpec('html', '打印 / PDF / HTML', 'html')
];

const UNSAFE_FILENAME_CHARS: string = '/\\:*?"<>|';
const LIGHTBOX_META_DIM_RE: RegExp = /\b\d+\s*[×xX]\s*\d+\b.*$/;

export function findExportScopeSpec(key: TopicExportScopeKey): TopicExportScopeSpec {
  for (let i = 0; i < TOPIC_EXPORT_SCOPES.length; i++) {
    if (TOPIC_EXPORT_SCOPES[i].key === key) {
      return TOPIC_EXPORT_SCOPES[i];
    }
  }
  return TOPIC_EXPORT_SCOPES[2];
}

export class TopicExportEngine {
  static readonly DEFAULT_BASE_ORIGIN: string = 'https://linux.do';

  private static isSmallActionPost(post: PostItem): boolean {
    return post.postType !== 1 || post.actionCode.trim().length > 0;
  }

  private static isDeletedPostHtml(html: string): boolean {
    if (html.includes('帖子已被作者删除')) {
      return true;
    }
    return html.toLowerCase().includes('(post deleted by author)');
  }

  static selectPostsForExport(
    detail: TopicDetail,
    scope: TopicExportScopeKey,
    fallbackFirstPost: PostItem | null = null,
    opUsernameFallback: string = ''
  ): PostItem[] {
    const sortedLoaded: PostItem[] = [];
    for (let i = 0; i < detail.posts.length; i++) {
      const p: PostItem = detail.posts[i];
      if (!TopicExportEngine.isSmallActionPost(p) && !TopicExportEngine.isDeletedPostHtml(p.cookedHtml)) {
        sortedLoaded.push(p);
      }
    }
    sortedLoaded.sort((a: PostItem, b: PostItem): number => a.postNumber - b.postNumber);

    if (scope === 'first_post_only') {
      for (let i = 0; i < sortedLoaded.length; i++) {
        if (sortedLoaded[i].postNumber === 1) {
          return [sortedLoaded[i]];
        }
      }
      if (
        fallbackFirstPost !== null &&
        !TopicExportEngine.isSmallActionPost(fallbackFirstPost) &&
        !TopicExportEngine.isDeletedPostHtml(fallbackFirstPost.cookedHtml)
      ) {
        return [fallbackFirstPost];
      }
      return [];
    }

    if (scope === 'loaded_op_posts') {
      let opName: string = detail.opUsername.trim();
      if (opName.length === 0) {
        for (let i = 0; i < sortedLoaded.length; i++) {
          if (sortedLoaded[i].postNumber === 1 && sortedLoaded[i].username.trim().length > 0) {
            opName = sortedLoaded[i].username.trim();
            break;
          }
        }
      }
      if (opName.length === 0) {
        opName = opUsernameFallback.trim();
      }
      const lowerOp: string = opName.toLowerCase();
      const out: PostItem[] = [];
      for (let i = 0; i < sortedLoaded.length; i++) {
        const p: PostItem = sortedLoaded[i];
        if (p.postNumber === 1 || (lowerOp.length > 0 && p.username.trim().toLowerCase() === lowerOp)) {
          out.push(p);
        }
      }
      return out;
    }

    return sortedLoaded;
  }

  static buildExportRangeHeader(
    detail: TopicDetail,
    scope: TopicExportScopeKey,
    posts: PostItem[]
  ): string {
    const scopeLabel: string = findExportScopeSpec(scope).label;
    let totalFloors: number = Math.max(1, detail.postsCount, detail.highestPostNumber);
    for (let i = 0; i < detail.posts.length; i++) {
      if (detail.posts[i].postNumber > totalFloors) {
        totalFloors = detail.posts[i].postNumber;
      }
    }
    for (let i = 0; i < posts.length; i++) {
      if (posts[i].postNumber > totalFloors) {
        totalFloors = posts[i].postNumber;
      }
    }
    if (posts.length === 0) {
      return '导出范围：当前已加载 0 层（全帖共 ' + totalFloors.toString() + ' 层） · ' + scopeLabel;
    }
    let minFloor: number = posts[0].postNumber;
    let maxFloor: number = posts[0].postNumber;
    for (let i = 1; i < posts.length; i++) {
      const num: number = posts[i].postNumber;
      if (num < minFloor) {
        minFloor = num;
      }
      if (num > maxFloor) {
        maxFloor = num;
      }
    }
    return '导出范围：当前已加载 ' + posts.length.toString() + ' 层（#' +
      minFloor.toString() + '–#' + maxFloor.toString() + ' / 全帖共 ' +
      totalFloors.toString() + ' 层） · ' + scopeLabel;
  }

  static buildSafeExportFilename(title: string, topicId: number, ext: string): string {
    let cleanExt: string = ext.trim().replace(/^\.+/, '').toLowerCase();
    if (cleanExt.length === 0) {
      cleanExt = 'md';
    }
    const rawTitle: string = title.trim();
    let buf: string = '';
    for (let i = 0; i < rawTitle.length; i++) {
      const ch: string = rawTitle.charAt(i);
      const code: number = rawTitle.charCodeAt(i);
      if (code < 32 || code === 127 || UNSAFE_FILENAME_CHARS.includes(ch)) {
        buf += '-';
      } else if (/\s/.test(ch)) {
        buf += ' ';
      } else {
        buf += ch;
      }
    }
    let sanitized: string = buf
      .replace(/\s+/g, ' ')
      .replace(/\s*-\s*/g, '-')
      .replace(/-{2,}/g, '-')
      .replace(/^[ \-.]+|[ \-.]+$/g, '');
    if (sanitized.length > 72) {
      sanitized = sanitized.slice(0, 72).replace(/^[ \-.]+|[ \-.]+$/g, '');
    }
    const base: string = sanitized.length === 0
      ? ('lindo-topic-' + topicId.toString())
      : (sanitized + '-' + topicId.toString());
    return base + '.' + cleanExt;
  }

  static normalizeExportUrl(rawUrl: string, baseOrigin: string = TopicExportEngine.DEFAULT_BASE_ORIGIN): string {
    const trimmed: string = rawUrl.trim();
    if (trimmed.length === 0) {
      return '';
    }
    const cleanBase: string = baseOrigin.replace(/\/+$/, '');
    const lower: string = trimmed.toLowerCase();
    if (
      lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('mailto:') ||
      lower.startsWith('#') ||
      lower.startsWith('data:')
    ) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:' + trimmed;
    }
    if (trimmed.startsWith('/')) {
      return cleanBase + trimmed;
    }
    return cleanBase + '/' + trimmed;
  }

  static cookedHtmlToMarkdown(
    html: string,
    baseOrigin: string = TopicExportEngine.DEFAULT_BASE_ORIGIN
  ): string {
    if (html.trim().length === 0) {
      return '';
    }
    const cleanBase: string = baseOrigin.replace(/\/+$/, '');
    const blocks: RichBlockNode[] = parseDiscourseCooked(html);
    const rawMd: string = TopicExportEngine.renderBlocksToMarkdown(blocks, cleanBase);
    const lines: string[] = rawMd.replace(/\r\n/g, '\n').split('\n');
    const trimmedLines: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      trimmedLines.push(lines[i].replace(/[ \t]+$/, ''));
    }
    return trimmedLines
      .join('\n')
      .replace(/\n{3,}/g, '\n\n')
      .trim();
  }

  static buildTopicMarkdown(
    detail: TopicDetail,
    scope: TopicExportScopeKey,
    posts: PostItem[],
    baseOrigin: string = TopicExportEngine.DEFAULT_BASE_ORIGIN
  ): string {
    const cleanBase: string = baseOrigin.replace(/\/+$/, '');
    const rangeHeader: string = TopicExportEngine.buildExportRangeHeader(detail, scope, posts);
    const topicTitle: string = detail.title.trim().length > 0
      ? detail.title.trim()
      : ('话题 #' + detail.id.toString());
    const parts: string[] = [];
    parts.push('# ' + topicTitle + '\n\n');
    parts.push('- 原帖链接：' + cleanBase + '/t/topic/' + detail.id.toString() + '\n');
    if (detail.categoryName.trim().length > 0) {
      let catLine: string = '- 所属版块：' + detail.categoryName.trim();
      if (detail.tags.length > 0) {
        const tagTokens: string[] = [];
        for (let i = 0; i < detail.tags.length; i++) {
          tagTokens.push('#' + detail.tags[i]);
        }
        catLine += ' · 标签：' + tagTokens.join(', ');
      }
      parts.push(catLine + '\n');
    } else if (detail.tags.length > 0) {
      const tagTokens: string[] = [];
      for (let i = 0; i < detail.tags.length; i++) {
        tagTokens.push('#' + detail.tags[i]);
      }
      parts.push('- 标签：' + tagTokens.join(', ') + '\n');
    }
    parts.push('- ' + rangeHeader + '\n\n');
    parts.push('---\n\n');

    for (let i = 0; i < posts.length; i++) {
      const post: PostItem = posts[i];
      if (i > 0) {
        parts.push('\n\n---\n\n');
      }
      const disp: string = post.displayName.trim();
      const authorLabel: string = (disp.length > 0 && disp !== post.username)
        ? (disp + ' (@' + post.username + ')')
        : ('@' + post.username);
      const timeRaw: string = post.createdAtIso.trim();
      const timeSuffix: string = timeRaw.length > 0 ? (' · ' + timeRaw) : '';
      parts.push('## #' + post.postNumber.toString() + ' ' + authorLabel + timeSuffix + '\n\n');
      const bodyMd: string = TopicExportEngine.cookedHtmlToMarkdown(post.cookedHtml, cleanBase);
      if (bodyMd.length > 0) {
        parts.push(bodyMd);
      } else {
        parts.push('_(无正文内容)_');
      }
    }
    parts.push('\n');
    return parts.join('');
  }

  static buildStandalonePrintHtml(
    detail: TopicDetail,
    scope: TopicExportScopeKey,
    posts: PostItem[],
    baseOrigin: string = TopicExportEngine.DEFAULT_BASE_ORIGIN
  ): string {
    const cleanBase: string = baseOrigin.replace(/\/+$/, '');
    const rangeHeader: string = TopicExportEngine.buildExportRangeHeader(detail, scope, posts);
    const rawTitle: string = detail.title.trim().length > 0
      ? detail.title.trim()
      : ('话题 #' + detail.id.toString());
    const safeTitle: string = TopicExportEngine.escapeHtml(rawTitle);
    const topicUrl: string = cleanBase + '/t/topic/' + detail.id.toString();

    const out: string[] = [];
    out.push('<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">');
    out.push('<meta name="viewport" content="width=device-width, initial-scale=1">');
    out.push('<title>' + safeTitle + '</title>');
    out.push('<style>');
    out.push('@page { margin: 16mm 14mm; }');
    out.push('* { box-sizing: border-box; }');
    out.push('body { font-family: -apple-system, BlinkMacSystemFont, "HarmonyOS Sans SC", "PingFang SC", "Noto Sans CJK SC", sans-serif; color: #1f2328; background: #ffffff; line-height: 1.68; font-size: 14.5px; max-width: 820px; margin: 0 auto; padding: 20px 16px 40px; word-wrap: break-word; }');
    out.push('header.topic-header { border-bottom: 1.5px solid #d8dee4; padding-bottom: 14px; margin-bottom: 20px; }');
    out.push('header.topic-header h1 { font-size: 22px; line-height: 1.38; margin: 0 0 10px 0; color: #111827; }');
    out.push('.topic-meta { font-size: 12.5px; color: #57606a; line-height: 1.6; }');
    out.push('.topic-range { display: inline-block; margin-top: 6px; padding: 3px 9px; border-radius: 6px; background: #f3f4f6; color: #374151; font-size: 12px; }');
    out.push('article.post-floor { padding: 14px 0 18px; border-bottom: 1px solid #e5e7eb; }');
    out.push('.floor-header { display: flex; justify-content: space-between; align-items: baseline; margin-bottom: 10px; font-size: 13px; color: #4b5563; page-break-after: avoid; }');
    out.push('.floor-author { font-weight: 600; color: #111827; }');
    out.push('.floor-num { font-weight: 600; color: #6b7280; }');
    out.push('.floor-body img { max-width: 100%; height: auto; border-radius: 6px; }');
    out.push('.floor-body img.emoji { width: 1.2em; height: 1.2em; vertical-align: -0.2em; border-radius: 0; }');
    out.push('.floor-body pre { background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 8px; padding: 11px 13px; overflow-x: auto; white-space: pre-wrap; word-break: break-word; font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace; font-size: 12.5px; page-break-inside: avoid; }');
    out.push('.floor-body code { background: #f3f4f6; padding: 1.5px 4.5px; border-radius: 4px; font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace; font-size: 0.92em; }');
    out.push('.floor-body pre code { background: transparent; padding: 0; }');
    out.push('.floor-body blockquote, .floor-body aside.quote { margin: 10px 0; padding: 8px 13px; border-left: 3.5px solid #d0d7de; background: #f8fafc; color: #475569; border-radius: 0 6px 6px 0; page-break-inside: avoid; }');
    out.push('.floor-body aside.quote .title { font-size: 12.5px; font-weight: 600; color: #334155; margin-bottom: 4px; }');
    out.push('.floor-body table { width: 100%; border-collapse: collapse; margin: 12px 0; font-size: 13px; page-break-inside: avoid; }');
    out.push('.floor-body th, .floor-body td { border: 1px solid #d0d7de; padding: 6px 10px; text-align: left; }');
    out.push('.floor-body th { background: #f6f8fa; font-weight: 600; }');
    out.push('.floor-body a { color: #0969da; text-decoration: none; }');
    out.push('</style></head><body>');

    out.push('<header class="topic-header">');
    out.push('<h1>' + safeTitle + '</h1>');
    out.push('<div class="topic-meta">');
    out.push('<div>原帖链接：<a href="' + TopicExportEngine.escapeHtml(topicUrl) + '">' + TopicExportEngine.escapeHtml(topicUrl) + '</a></div>');
    if (detail.categoryName.trim().length > 0 || detail.tags.length > 0) {
      let metaLine: string = '<div>';
      if (detail.categoryName.trim().length > 0) {
        metaLine += '版块：' + TopicExportEngine.escapeHtml(detail.categoryName.trim());
      }
      if (detail.tags.length > 0) {
        if (detail.categoryName.trim().length > 0) {
          metaLine += ' · ';
        }
        const tagTokens: string[] = [];
        for (let i = 0; i < detail.tags.length; i++) {
          tagTokens.push('#' + detail.tags[i]);
        }
        metaLine += '标签：' + TopicExportEngine.escapeHtml(tagTokens.join(' '));
      }
      metaLine += '</div>';
      out.push(metaLine);
    }
    out.push('<div class="topic-range">' + TopicExportEngine.escapeHtml(rangeHeader) + '</div>');
    out.push('</div></header>');

    for (let i = 0; i < posts.length; i++) {
      const post: PostItem = posts[i];
      const disp: string = post.displayName.trim();
      const authorLabel: string = (disp.length > 0 && disp !== post.username)
        ? (disp + ' (@' + post.username + ')')
        : ('@' + post.username);
      const timeText: string = post.createdAtIso.trim();
      out.push('<article class="post-floor">');
      out.push('<div class="floor-header">');
      out.push('<span class="floor-author">' + TopicExportEngine.escapeHtml(authorLabel) + '</span>');
      let numHtml: string = '<span class="floor-num">#' + post.postNumber.toString();
      if (timeText.length > 0) {
        numHtml += ' · ' + TopicExportEngine.escapeHtml(timeText);
      }
      numHtml += '</span></div>';
      out.push(numHtml);
      out.push('<div class="floor-body">');
      out.push(TopicExportEngine.sanitizeCookedHtmlForPrint(post.cookedHtml, cleanBase));
      out.push('</div></article>');
    }
    out.push('</body></html>');
    return out.join('');
  }

  static sanitizeCookedHtmlForPrint(html: string, baseOrigin: string = TopicExportEngine.DEFAULT_BASE_ORIGIN): string {
    if (html.trim().length === 0) {
      return '';
    }
    let clean: string = html;
    // Strip active / dangerous / metadata elements
    clean = clean.replace(/<(script|iframe|object|embed|form|textarea|style|button)\b[^>]*>[\s\S]*?<\/\1>/gi, '');
    clean = clean.replace(/<(script|iframe|object|embed|form|input|button|textarea|style|link|meta|base|source)\b[^>]*\/?>/gi, '');
    // Strip lightbox dimension overlays (`<div class="meta">...</div>`)
    clean = clean.replace(/<div\b[^>]*class\s*=\s*["'][^"']*\bmeta\b[^"']*["'][^>]*>[\s\S]*?<\/div>/gi, '');
    // Force `<details>` open in print view
    clean = clean.replace(/<details(\b[^>]*)>/gi, (_m: string, attrs: string): string => {
      if (/\bopen\b/i.test(attrs)) {
        return '<details' + attrs + '>';
      }
      return '<details open="open"' + attrs + '>';
    });
    // Strip inline event handlers `on*="..."` / `on*='...'` / unquoted `on*=...`
    clean = clean.replace(/\s+on[a-z0-9_-]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '');
    // Strip srcset / sizes / data-srcset
    clean = clean.replace(/\s+(?:srcset|sizes|data-srcset)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '');
    // Sanitize & normalize href / src / xlink:href
    clean = clean.replace(
      /\s+(href|src|xlink:href)\s*=\s*("([^"]*)"|'([^']*)')/gi,
      (_full: string, attrName: string, _quoted: string, dqVal?: string, sqVal?: string): string => {
        const rawVal: string = decodeHtmlEntities((dqVal ?? sqVal ?? '').trim());
        if (/^javascript:/i.test(rawVal) || /^vbscript:/i.test(rawVal)) {
          return '';
        }
        const normalized: string = TopicExportEngine.normalizeExportUrl(rawVal, baseOrigin);
        return ' ' + attrName + '="' + TopicExportEngine.escapeHtml(normalized) + '"';
      }
    );
    return clean;
  }

  private static renderBlocksToMarkdown(blocks: RichBlockNode[], baseOrigin: string): string {
    const out: string[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const b: RichBlockNode = blocks[i];
      if (b.kind === 'heading') {
        const level: number = Math.max(1, Math.min(6, b.level));
        const text: string = TopicExportEngine.renderSpansToMarkdown(b.spans, baseOrigin).replace(/\n+/g, ' ').trim();
        if (text.length > 0) {
          out.push('#'.repeat(level) + ' ' + text);
        }
      } else if (b.kind === 'paragraph') {
        const text: string = TopicExportEngine.renderSpansToMarkdown(b.spans, baseOrigin).trim();
        if (text.length > 0) {
          out.push(text);
        }
      } else if (b.kind === 'divider') {
        out.push('---');
      } else if (b.kind === 'code') {
        const rawCode: string = b.text.replace(/[\r\n]+$/, '');
        const fence: string = TopicExportEngine.chooseCodeFence(rawCode);
        const rawLang: string = b.lang.trim().toLowerCase();
        const lang: string = (rawLang === 'auto' || rawLang === 'plaintext' || rawLang === 'text') ? '' : b.lang.trim();
        out.push(fence + lang + '\n' + rawCode + '\n' + fence);
      } else if (b.kind === 'math') {
        const cleanMath: string = b.text.trim().replace(/^\$\$\s*/, '').replace(/\s*\$\$$/, '').trim();
        if (cleanMath.length > 0) {
          out.push('$$\n' + cleanMath + '\n$$');
        }
      } else if (b.kind === 'quote') {
        const qLines: string[] = [];
        const qUser: string = b.quoteUser.trim();
        if (qUser.length > 0) {
          const floorPart: string = b.quotePostNumber > 0 ? (' (#' + b.quotePostNumber.toString() + ')') : '';
          qLines.push('**@' + qUser + floorPart + ':**');
        } else if (b.quoteTitle.trim().length > 0) {
          qLines.push('**' + b.quoteTitle.trim() + '**');
        }
        const innerMd: string = b.innerBlocks.length > 0
          ? TopicExportEngine.renderBlocksToMarkdown(b.innerBlocks, baseOrigin)
          : TopicExportEngine.renderSpansToMarkdown(b.spans, baseOrigin).trim();
        if (innerMd.length > 0) {
          const splitInner: string[] = innerMd.split('\n');
          for (let li = 0; li < splitInner.length; li++) {
            qLines.push(splitInner[li]);
          }
        }
        if (qLines.length > 0) {
          const formatted: string[] = [];
          for (let li = 0; li < qLines.length; li++) {
            formatted.push(qLines[li].trim().length === 0 ? '>' : ('> ' + qLines[li]));
          }
          out.push(formatted.join('\n'));
        }
      } else if (b.kind === 'callout') {
        const header: string = '[!' + (b.calloutKind.trim().toUpperCase() || 'NOTE') + ']' +
          (b.calloutTitle.trim().length > 0 ? (' ' + b.calloutTitle.trim()) : '');
        const innerMd: string = TopicExportEngine.renderBlocksToMarkdown(b.innerBlocks, baseOrigin);
        const lines: string[] = [header];
        if (innerMd.length > 0) {
          const splitInner: string[] = innerMd.split('\n');
          for (let li = 0; li < splitInner.length; li++) {
            lines.push(splitInner[li]);
          }
        }
        const formatted: string[] = [];
        for (let li = 0; li < lines.length; li++) {
          formatted.push(lines[li].trim().length === 0 ? '>' : ('> ' + lines[li]));
        }
        out.push(formatted.join('\n'));
      } else if (b.kind === 'details' || b.kind === 'spoiler_block') {
        const summary: string = b.summaryTitle.trim().length > 0
          ? b.summaryTitle.trim()
          : (b.kind === 'spoiler_block' ? '剧透内容' : '详情');
        const innerMd: string = b.innerBlocks.length > 0
          ? TopicExportEngine.renderBlocksToMarkdown(b.innerBlocks, baseOrigin)
          : TopicExportEngine.renderSpansToMarkdown(b.spans, baseOrigin).trim();
        let blockStr: string = '<details>\n<summary>' + summary + '</summary>\n\n';
        if (innerMd.length > 0) {
          blockStr += innerMd + '\n\n';
        }
        blockStr += '</details>';
        out.push(blockStr);
      } else if (b.kind === 'list') {
        const itemLines: string[] = [];
        for (let li = 0; li < b.listItems.length; li++) {
          const prefix: string = b.ordered ? ((b.listStart + li).toString() + '. ') : '- ';
          let itemMd: string = TopicExportEngine.renderSpansToMarkdown(b.listItems[li], baseOrigin).trim();
          if (itemMd.startsWith('☑️ ')) {
            itemMd = '[x] ' + itemMd.slice(3).trim();
          } else if (itemMd.startsWith('⬜ ')) {
            itemMd = '[ ] ' + itemMd.slice(2).trim();
          }
          const lines: string[] = itemMd.split('\n');
          const nonEmpty: string[] = [];
          for (let k = 0; k < lines.length; k++) {
            const t: string = lines[k].trim();
            if (t.length > 0) {
              nonEmpty.push(t);
            }
          }
          itemLines.push(prefix + nonEmpty.join('\n  '));
        }
        if (itemLines.length > 0) {
          out.push(itemLines.join('\n'));
        }
      } else if (b.kind === 'table') {
        const tableMd: string = TopicExportEngine.renderTableToMarkdown(b, baseOrigin);
        if (tableMd.length > 0) {
          out.push(tableMd);
        }
      } else if (b.kind === 'image_gallery') {
        const imgParts: string[] = [];
        for (let im = 0; im < b.images.length; im++) {
          const item: RichImageItem = b.images[im];
          const url: string = TopicExportEngine.normalizeExportUrl(item.resolvedFullUrl(), baseOrigin);
          if (url.length === 0) {
            continue;
          }
          const cleanAlt: string = item.alt
            .replace(LIGHTBOX_META_DIM_RE, '')
            .trim()
            .replace(/\]/g, '\\]');
          imgParts.push('![' + cleanAlt + '](' + url + ')');
        }
        if (imgParts.length > 0) {
          out.push(imgParts.join('\n\n'));
        }
      } else if (b.kind === 'onebox') {
        const url: string = TopicExportEngine.normalizeExportUrl(b.oneboxUrl, baseOrigin);
        const title: string = b.oneboxTitle.trim().length > 0 ? b.oneboxTitle.trim() : url;
        if (url.length > 0) {
          let line: string = '[' + title + '](' + url + ')';
          if (b.oneboxDesc.trim().length > 0) {
            line += '\n> ' + b.oneboxDesc.trim().replace(/\n+/g, ' ');
          }
          out.push(line);
        }
      } else if (b.kind === 'media') {
        const url: string = TopicExportEngine.normalizeExportUrl(b.mediaUrl, baseOrigin);
        const label: string = b.mediaLabel.trim().length > 0 ? b.mediaLabel.trim() : url;
        if (url.length > 0) {
          out.push('[' + label + '](' + url + ')');
        }
      } else if (b.kind === 'poll') {
        const pLines: string[] = [];
        pLines.push('**投票' + (b.pollTitle.trim().length > 0 ? ('：' + b.pollTitle.trim()) : '') + '**');
        for (let pi = 0; pi < b.pollFallbackOptions.length; pi++) {
          pLines.push('- ' + b.pollFallbackOptions[pi]);
        }
        out.push(pLines.join('\n'));
      }
    }
    return out.join('\n\n');
  }

  private static renderTableToMarkdown(block: RichBlockNode, baseOrigin: string): string {
    const allRows: string[][] = [];
    if (block.tableHeaderRich.length > 0) {
      const hRow: string[] = [];
      for (let i = 0; i < block.tableHeaderRich.length; i++) {
        hRow.push(TopicExportEngine.formatTableCell(
          TopicExportEngine.renderSpansToMarkdown(block.tableHeaderRich[i], baseOrigin)
        ));
      }
      allRows.push(hRow);
    } else if (block.tableHeaders.length > 0) {
      const hRow: string[] = [];
      for (let i = 0; i < block.tableHeaders.length; i++) {
        hRow.push(TopicExportEngine.formatTableCell(block.tableHeaders[i]));
      }
      allRows.push(hRow);
    }

    if (block.tableRowsRich.length > 0) {
      for (let r = 0; r < block.tableRowsRich.length; r++) {
        const rowSpans: Array<RichInlineSpan[]> = block.tableRowsRich[r];
        const rowOut: string[] = [];
        for (let c = 0; c < rowSpans.length; c++) {
          rowOut.push(TopicExportEngine.formatTableCell(
            TopicExportEngine.renderSpansToMarkdown(rowSpans[c], baseOrigin)
          ));
        }
        allRows.push(rowOut);
      }
    } else {
      for (let r = 0; r < block.tableRows.length; r++) {
        const rowCells: string[] = block.tableRows[r];
        const rowOut: string[] = [];
        for (let c = 0; c < rowCells.length; c++) {
          rowOut.push(TopicExportEngine.formatTableCell(rowCells[c]));
        }
        allRows.push(rowOut);
      }
    }

    if (allRows.length === 0) {
      return '';
    }
    let colCount: number = 1;
    for (let i = 0; i < allRows.length; i++) {
      if (allRows[i].length > colCount) {
        colCount = allRows[i].length;
      }
    }
    const formatRow = (cells: string[]): string => {
      const padded: string[] = [];
      for (let c = 0; c < colCount; c++) {
        padded.push(c < cells.length ? cells[c] : '');
      }
      return '| ' + padded.join(' | ') + ' |';
    };
    const sepCells: string[] = [];
    for (let c = 0; c < colCount; c++) {
      sepCells.push('---');
    }
    const lines: string[] = [];
    lines.push(formatRow(allRows[0]));
    lines.push('| ' + sepCells.join(' | ') + ' |');
    for (let r = 1; r < allRows.length; r++) {
      lines.push(formatRow(allRows[r]));
    }
    return lines.join('\n');
  }

  private static formatTableCell(raw: string): string {
    const parts: string[] = raw.replace(/\r\n/g, '\n').split('\n');
    const cleanParts: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const t: string = parts[i].trim();
      if (t.length > 0) {
        cleanParts.push(t);
      }
    }
    return cleanParts.join('<br>').replace(/\|/g, '\\|');
  }

  private static renderSpansToMarkdown(spans: RichInlineSpan[], baseOrigin: string): string {
    const out: string[] = [];
    for (let i = 0; i < spans.length; i++) {
      const sp: RichInlineSpan = spans[i];
      if (sp.kind === 'emoji') {
        const rawCode: string = sp.text.trim();
        if (rawCode.startsWith(':') && rawCode.endsWith(':')) {
          const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(rawCode);
          out.push(uni.length > 0 ? uni : rawCode);
        } else if (rawCode.length > 0) {
          out.push(rawCode);
        }
        continue;
      }
      if (sp.code || sp.kind === 'code') {
        out.push(TopicExportEngine.wrapInlineCode(sp.text));
        continue;
      }
      if (sp.kind === 'mention') {
        const mText: string = sp.text.trim();
        out.push(mText.startsWith('@') || mText.startsWith('#') ? mText : ('@' + mText));
        continue;
      }
      if (sp.kind === 'footnote') {
        const noteBody: string = sp.url.trim();
        out.push(noteBody.length > 0 ? (sp.text + ' (' + noteBody + ')') : sp.text);
        continue;
      }
      let seg: string = sp.text;
      if (seg.length === 0 && sp.url.trim().length === 0) {
        continue;
      }
      if (sp.bold && seg.trim().length > 0) {
        seg = '**' + seg.trim() + '**';
      }
      if (sp.italic && seg.trim().length > 0) {
        seg = '*' + seg.trim() + '*';
      }
      if (sp.strike && seg.trim().length > 0) {
        seg = '~~' + seg.trim() + '~~';
      }
      if (sp.kind === 'link' || sp.url.trim().length > 0) {
        const href: string = TopicExportEngine.normalizeExportUrl(sp.url, baseOrigin);
        const label: string = seg.trim().length > 0 ? seg.trim() : href;
        out.push(href.length > 0 ? ('[' + label + '](' + href + ')') : label);
      } else {
        out.push(seg);
      }
    }
    return out.join('');
  }

  static wrapInlineCode(text: string): string {
    if (text.length === 0) {
      return '``';
    }
    let maxTicks: number = 0;
    let cur: number = 0;
    for (let i = 0; i < text.length; i++) {
      if (text.charAt(i) === '`') {
        cur += 1;
        if (cur > maxTicks) {
          maxTicks = cur;
        }
      } else {
        cur = 0;
      }
    }
    const fence: string = '`'.repeat(maxTicks + 1);
    const pad: string = (text.startsWith('`') || text.endsWith('`')) ? ' ' : '';
    return fence + pad + text + pad + fence;
  }

  static chooseCodeFence(code: string): string {
    let maxTicks: number = 2;
    let cur: number = 0;
    for (let i = 0; i < code.length; i++) {
      if (code.charAt(i) === '`') {
        cur += 1;
        if (cur > maxTicks) {
          maxTicks = cur;
        }
      } else {
        cur = 0;
      }
    }
    return '`'.repeat(Math.max(3, maxTicks + 1));
  }

  static escapeHtml(raw: string): string {
    let out: string = '';
    for (let i = 0; i < raw.length; i++) {
      const ch: string = raw.charAt(i);
      if (ch === '&') {
        out += '&amp;';
      } else if (ch === '<') {
        out += '&lt;';
      } else if (ch === '>') {
        out += '&gt;';
      } else if (ch === '"') {
        out += '&quot;';
      } else if (ch === "'") {
        out += '&#39;';
      } else {
        out += ch;
      }
    }
    return out;
  }
}
