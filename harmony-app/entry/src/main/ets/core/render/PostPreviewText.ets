/**
 * PostPreviewText — Discourse 引用摘录与纯文本预览辅助工具。
 *
 * 对齐 Android 端 `PostPreviewText.kt` Quote 构建与 HTML 纯文本清洗规则：
 * 1. 剥离嵌套引用（`<aside class="quote">` 与 `<blockquote>`），避免套娃引用
 * 2. 剧透内容脱敏为「［剧透内容］」
 * 3. Emoji `<img>` 还原为 `:shortcode:` / alt，普通图片 / lightbox 替换为「［图片］」或「图片」
 * 4. 清理 `[IMG_xxx]` / `[Screenshot_xxx]` 命名占位符
 * 5. 转义 `[/quote]`（`&#91;/quote]`），防止提前闭合外层 BBCode
 */

const NAMED_IMAGE_PLACEHOLDER_RE: RegExp = /\[(?:IMG|PXL|DSC|Screenshot)[-_ ][^\]\r\n]+\]/gi;

function extractHtmlAttr(attrs: string, name: string): string {
  const doubleQuoted: RegExp = new RegExp(`\\b${name}\\s*=\\s*"([^"]*)"`, 'i');
  const m1: RegExpExecArray | null = doubleQuoted.exec(attrs);
  if (m1 !== null && m1.length > 1) {
    return m1[1] ?? '';
  }
  const singleQuoted: RegExp = new RegExp(`\\b${name}\\s*=\\s*'([^']*)'`, 'i');
  const m2: RegExpExecArray | null = singleQuoted.exec(attrs);
  if (m2 !== null && m2.length > 1) {
    return m2[1] ?? '';
  }
  return '';
}

function decodeHtmlEntities(raw: string): string {
  let out: string = raw
    .replace(/&nbsp;/gi, ' ')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, "'")
    .replace(/&apos;/gi, "'")
    .replace(/&amp;/gi, '&');
  out = out.replace(/&#x([0-9a-fA-F]+);/g, (_match: string, hex: string): string => {
    const cp: number = Number.parseInt(hex, 16);
    if (!Number.isNaN(cp) && cp >= 0 && cp <= 0x10FFFF) {
      return String.fromCodePoint(cp);
    }
    return '';
  });
  out = out.replace(/&#([0-9]+);/g, (_match: string, dec: string): string => {
    const cp: number = Number.parseInt(dec, 10);
    if (!Number.isNaN(cp) && cp >= 0 && cp <= 0x10FFFF) {
      return String.fromCodePoint(cp);
    }
    return '';
  });
  return out;
}

/**
 * 按标签深度移除匹配指定 tag + class 条件的嵌套块，避免内层同名标签提前截断外层。
 */
function stripNestedTagBlocks(
  html: string,
  tagName: string,
  requiredClassSubstring: string,
  replacement: string
): string {
  const lowerTag: string = tagName.toLowerCase();
  const tokenRegex: RegExp = new RegExp(`<(\\/?)${lowerTag}\\b([^>]*)>`, 'gi');
  const resultParts: string[] = [];
  let cursor: number = 0;
  let depth: number = 0;
  let match: RegExpExecArray | null = tokenRegex.exec(html);

  while (match !== null) {
    const isClose: boolean = (match[1] ?? '') === '/';
    const attrs: string = match[2] ?? '';
    const matchIndex: number = match.index;
    const matchEnd: number = matchIndex + match[0].length;

    if (depth === 0) {
      if (!isClose) {
        const cls: string = extractHtmlAttr(attrs, 'class').toLowerCase();
        const matchesClass: boolean = requiredClassSubstring.length === 0 || cls.includes(requiredClassSubstring);
        if (matchesClass) {
          resultParts.push(html.slice(cursor, matchIndex));
          depth = 1;
          cursor = matchEnd;
        }
      }
    } else {
      if (!isClose) {
        depth += 1;
      } else {
        depth -= 1;
        if (depth === 0) {
          if (replacement.length > 0) {
            resultParts.push(replacement);
          }
          cursor = matchEnd;
        }
      }
    }
    if (tokenRegex.lastIndex === match.index) {
      tokenRegex.lastIndex += 1;
    }
    match = tokenRegex.exec(html);
  }

  if (depth === 0) {
    resultParts.push(html.slice(cursor));
  } else if (replacement.length > 0) {
    resultParts.push(replacement);
  }
  return resultParts.join('');
}

/**
 * 对齐 Android `postPreviewText(cookedHtml)`：单行干净预览文本（用于子回复、被回复预览条、本地摘要、帖内搜索）。
 */
export function postPreviewText(cookedHtml: string, maxChars: number = 0): string {
  if (!cookedHtml || cookedHtml.trim().length === 0) {
    return '';
  }
  let text: string = cookedHtml;
  text = stripNestedTagBlocks(text, 'aside', 'quote', ' ');
  text = stripNestedTagBlocks(text, 'blockquote', '', ' ');

  text = stripNestedTagBlocks(text, 'div', 'spoiler', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'span', 'spoiler', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'div', 'spoiled', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'span', 'spoiled', '［剧透内容］');
  text = text.replace(/\[spoiler\][\s\S]*?\[\/spoiler\]/gi, '［剧透内容］');

  text = stripNestedTagBlocks(text, 'div', 'lightbox-wrapper', ' 图片 ');
  text = stripNestedTagBlocks(text, 'a', 'lightbox', ' 图片 ');

  text = text.replace(/<img\b([^>]*)>/gi, (_full: string, attrs: string): string => {
    const cls: string = extractHtmlAttr(attrs, 'class').toLowerCase();
    const src: string = extractHtmlAttr(attrs, 'src').toLowerCase();
    const alt: string = extractHtmlAttr(attrs, 'alt');
    const title: string = extractHtmlAttr(attrs, 'title');
    if (cls.includes('avatar') || src.includes('/user_avatar/')) {
      return '';
    }
    const isEmoji: boolean =
      cls.includes('emoji') ||
      src.includes('/images/emoji/') ||
      src.includes('/emoji/') ||
      (title.startsWith(':') && title.endsWith(':'));
    if (isEmoji) {
      if (alt.trim().length > 0) {
        return alt;
      }
      if (title.trim().length > 0) {
        return title;
      }
      return '';
    }
    return ' 图片 ';
  });

  text = text.replace(/<br\s*\/?>/gi, ' ');
  text = text.replace(/<\/(p|div|li|h[1-6]|pre|tr)>/gi, ' ');
  text = text.replace(/<[^>]+>/g, '');
  text = decodeHtmlEntities(text);
  text = text.replace(NAMED_IMAGE_PLACEHOLDER_RE, '图片');
  let clean: string = text.replace(/\s+/g, ' ').trim();
  if (maxChars > 0 && clean.length > maxChars) {
    clean = clean.slice(0, maxChars).trimEnd() + '…';
  }
  return clean;
}

export function extractQuoteSnippet(cookedHtml: string, maxChars: number = 280): string {
  if (!cookedHtml || cookedHtml.trim().length === 0) {
    return '';
  }
  let text: string = cookedHtml;
  // 1. 先移除嵌套引用块
  text = stripNestedTagBlocks(text, 'aside', 'quote', ' ');
  text = stripNestedTagBlocks(text, 'blockquote', '', ' ');

  // 2. 替换 spoiler 剧透块（先替换 HTML 再替换 BBCode）
  text = stripNestedTagBlocks(text, 'div', 'spoiler', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'span', 'spoiler', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'div', 'spoiled', '［剧透内容］');
  text = stripNestedTagBlocks(text, 'span', 'spoiled', '［剧透内容］');
  text = text.replace(/\[spoiler\][\s\S]*?\[\/spoiler\]/gi, '［剧透内容］');

  // 3. 图片与 Emoji 替换
  text = stripNestedTagBlocks(text, 'div', 'lightbox-wrapper', '［图片］');
  text = text.replace(/<img\b([^>]*)>/gi, (_full: string, attrs: string): string => {
    const cls: string = extractHtmlAttr(attrs, 'class').toLowerCase();
    const src: string = extractHtmlAttr(attrs, 'src').toLowerCase();
    const alt: string = extractHtmlAttr(attrs, 'alt');
    const title: string = extractHtmlAttr(attrs, 'title');
    if (cls.includes('avatar') || src.includes('/user_avatar/')) {
      return '';
    }
    const isEmoji: boolean =
      cls.includes('emoji') ||
      src.includes('/images/emoji/') ||
      src.includes('/emoji/') ||
      (title.startsWith(':') && title.endsWith(':'));
    if (isEmoji) {
      if (alt.trim().length > 0) {
        return alt;
      }
      if (title.trim().length > 0) {
        return title;
      }
      return '';
    }
    return '［图片］';
  });

  // 4. 保留常见块级换行
  text = text.replace(/<br\s*\/?>/gi, '\n');
  text = text.replace(/<\/(p|div|li|h[1-6]|pre|tr)>/gi, '\n');

  // 5. 清除剩余 HTML 标签并解码实体
  text = text.replace(/<[^>]+>/g, '');
  text = decodeHtmlEntities(text);
  text = text.replace(NAMED_IMAGE_PLACEHOLDER_RE, '［图片］');

  // 6. 归一化空白与换行
  const rawLines: string[] = text.split('\n');
  const cleanLines: string[] = [];
  for (let i: number = 0; i < rawLines.length; i++) {
    const line: string = rawLines[i].replace(/\s+/g, ' ').trim();
    if (line.length > 0) {
      cleanLines.push(line);
    }
  }
  let normalized: string = cleanLines.join('\n').trim();
  if (normalized.length > maxChars) {
    normalized = normalized.slice(0, maxChars).trimEnd() + '…';
  }
  // 7. 转义闭合 quote 标签，避免破坏 outer quote BBCode
  return normalized.replace(/\[\/quote\]/gi, '&#91;/quote]');
}

export function buildDiscourseQuote(
  username: string,
  postNumber: number,
  topicId: number,
  cookedHtml: string,
  maxChars: number = 280
): string {
  const safeUser: string = username.replace(/"/g, '').trim();
  const snippet: string = extractQuoteSnippet(cookedHtml, maxChars);
  const header: string = `[quote="${safeUser}, post:${postNumber}, topic:${topicId}"]`;
  if (snippet.length === 0) {
    return `${header}\n[/quote]\n\n`;
  }
  return `${header}\n${snippet}\n[/quote]\n\n`;
}

export function buildDiscourseQuoteFromSelection(
  username: string,
  postNumber: number,
  topicId: number,
  selectedText: string
): string {
  const safeUser: string = username.replace(/"/g, '').trim();
  const safeText: string = selectedText.trim().replace(/\[\/quote\]/gi, '&#91;/quote]');
  const header: string = `[quote="${safeUser}, post:${postNumber}, topic:${topicId}"]`;
  if (safeText.length === 0) {
    return `${header}\n[/quote]\n\n`;
  }
  return `${header}\n${safeText}\n[/quote]\n\n`;
}
