import type { PostItemModel, TopicDetailModel, TopicSummary } from "./types";

export type TopicMarkdownExportScope = "op" | "loaded" | "full_raw";

/**
 * Lightweight deterministic HTML-to-Markdown fallback used when Discourse `/raw/`
 * or `/posts/{id}.json` raw source is unavailable (offline, guest rate-limit, or cached post).
 */
export function cookedHtmlToMarkdownFallback(html: string): string {
  if (!html || !html.trim()) return "";
  let text = html;

  // Preserve fenced code blocks with optional language class
  text = text.replace(
    /<pre[^>]*>\s*<code(?:[^>]*class="[^"]*lang-([a-zA-Z0-9_+-]+)[^"]*"[^>]*)?>([\s\S]*?)<\/code>\s*<\/pre>/gi,
    (_m, lang: string | undefined, code: string) => {
      const decoded = decodeBasicHtmlEntities(code).replace(/\r\n/g, "\n").trimEnd();
      const fenceLang = (lang || "").trim();
      return `\n\n\`\`\`${fenceLang}\n${decoded}\n\`\`\`\n\n`;
    }
  );

  // Images
  text = text.replace(
    /<img\b[^>]*>/gi,
    (tag) => {
      const src = extractHtmlAttr(tag, "src");
      if (!src) return "";
      const alt = decodeBasicHtmlEntities(extractHtmlAttr(tag, "alt") || "").trim();
      return `![${alt}](${src})`;
    }
  );

  // Links
  text = text.replace(
    /<a\b([^>]*)>([\s\S]*?)<\/a>/gi,
    (_m, attrs: string, inner: string) => {
      const href = extractHtmlAttr(attrs, "href");
      const label = stripHtmlTags(inner).trim();
      if (!href) return label;
      if (!label || label === href) return href;
      return `[${label}](${href})`;
    }
  );

  // Headings h1..h6
  text = text.replace(
    /<h([1-6])\b[^>]*>([\s\S]*?)<\/h\1>/gi,
    (_m, level: string, inner: string) => {
      const hashes = "#".repeat(Math.min(6, Math.max(1, Number(level))));
      return `\n\n${hashes} ${stripHtmlTags(inner).trim()}\n\n`;
    }
  );

  // Blockquotes
  text = text.replace(
    /<blockquote\b[^>]*>([\s\S]*?)<\/blockquote>/gi,
    (_m, inner: string) => {
      const cleaned = cookedHtmlToMarkdownFallback(inner).trim();
      if (!cleaned) return "";
      const quoted = cleaned
        .split("\n")
        .map((line) => `> ${line}`)
        .join("\n");
      return `\n\n${quoted}\n\n`;
    }
  );

  // Inline formatting
  text = text.replace(/<code\b[^>]*>([\s\S]*?)<\/code>/gi, (_m, inner: string) => {
    const clean = decodeBasicHtmlEntities(stripHtmlTags(inner));
    return `\`${clean.replace(/`/g, "\\`")}\``;
  });
  text = text.replace(/<(strong|b)\b[^>]*>([\s\S]*?)<\/\1>/gi, (_m, _t, inner: string) => `**${stripHtmlTags(inner)}**`);
  text = text.replace(/<(em|i)\b[^>]*>([\s\S]*?)<\/\1>/gi, (_m, _t, inner: string) => `*${stripHtmlTags(inner)}*`);
  text = text.replace(/<(del|s)\b[^>]*>([\s\S]*?)<\/\1>/gi, (_m, _t, inner: string) => `~~${stripHtmlTags(inner)}~~`);

  // Lists & line breaks
  text = text.replace(/<li\b[^>]*>([\s\S]*?)<\/li>/gi, (_m, inner: string) => `\n- ${stripHtmlTags(inner).trim()}`);
  text = text.replace(/<hr\b[^>]*\/?>/gi, "\n\n---\n\n");
  text = text.replace(/<br\s*\/?>/gi, "\n");
  text = text.replace(/<\/(p|div|section|article|aside|ul|ol|table|tr)>/gi, "\n\n");

  text = decodeBasicHtmlEntities(stripHtmlTags(text));
  return text
    .replace(/\r\n/g, "\n")
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

function extractHtmlAttr(fragment: string, attrName: string): string {
  const re = new RegExp(`\\b${attrName}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, "i");
  const m = fragment.match(re);
  return m ? (m[1] ?? m[2] ?? m[3] ?? "") : "";
}

function stripHtmlTags(input: string): string {
  return input.replace(/<[^>]+>/g, "");
}

function decodeBasicHtmlEntities(input: string): string {
  return input
    .replace(/&nbsp;/gi, " ")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&amp;/gi, "&")
    .replace(/&#(\d+);/g, (_m, dec: string) => {
      const code = Number(dec);
      return Number.isFinite(code) && code > 0 ? String.fromCodePoint(code) : "";
    });
}

export function buildMarkdownExportFileName(topicId: number, title: string): string {
  const cleanTitle = (title || `topic-${topicId}`)
    .replace(/[<>:"/\\|?*\u0000-\u001F]/g, "_")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 64);
  return `${cleanTitle || `topic-${topicId}`}-${topicId}.md`;
}

export interface BuildTopicMarkdownInput {
  summary: TopicSummary;
  detail: TopicDetailModel | null;
  scope: TopicMarkdownExportScope;
  rawByPostId?: Record<number, string>;
  fullRawText?: string | null;
  exportedAtIso?: string;
}

export function buildTopicMarkdownDocument(input: BuildTopicMarkdownInput): {
  fileName: string;
  markdown: string;
  postCountExported: number;
} {
  const { summary, detail, scope, rawByPostId = {}, fullRawText, exportedAtIso } = input;
  const title = (detail?.title || summary.title || `话题 #${summary.id}`).trim();
  const topicUrl = `https://linux.do/t/topic/${summary.id}`;
  const category = (detail?.categoryName || summary.categoryName || "").trim();
  const tags = (detail?.tags?.length ? detail.tags : summary.tags) ?? [];
  const author = detail?.opUsername || summary.originalPoster?.username || "";
  const exportedAt = exportedAtIso || new Date().toISOString();

  const headerLines: string[] = [
    `# ${title}`,
    "",
    `- **来源链接**：${topicUrl}`,
  ];
  if (author) headerLines.push(`- **楼主**：@${author}`);
  if (category) headerLines.push(`- **分类**：${category}`);
  if (tags.length > 0) headerLines.push(`- **标签**：${tags.map((t) => `\`${t}\``).join(" ")}`);
  headerLines.push(`- **总楼层**：${detail?.postsCount ?? summary.postsCount ?? 1}`);
  headerLines.push(`- **导出时间**：${exportedAt}`);
  headerLines.push("", "---", "");

  if (scope === "full_raw" && fullRawText && fullRawText.trim().length > 0) {
    const body = fullRawText.replace(/\r\n/g, "\n").trim();
    return {
      fileName: buildMarkdownExportFileName(summary.id, title),
      markdown: `${headerLines.join("\n")}${body}\n`,
      postCountExported: detail?.postsCount ?? summary.postsCount ?? 1,
    };
  }

  const allPosts: PostItemModel[] = (detail?.posts ?? []).filter(
    (p) => !p.isDeletedTombstone && !p.isSmallAction
  );
  const selectedPosts =
    scope === "op"
      ? allPosts.filter((p) => p.postNumber === 1).slice(0, 1)
      : allPosts;

  const sections: string[] = [];
  for (const post of selectedPosts) {
    const rawCandidate = (rawByPostId[post.id] ?? post.raw ?? "").trim();
    const content = rawCandidate || cookedHtmlToMarkdownFallback(post.cookedHtml || "");
    const authorLabel =
      post.displayName && post.displayName.toLowerCase() !== post.username.toLowerCase()
        ? `${post.displayName} (@${post.username})`
        : `@${post.username}`;
    const replySuffix =
      post.replyToPostNumber && post.replyToPostNumber > 0
        ? ` · 回复 #${post.replyToPostNumber}`
        : "";
    const metaLine = `## #${post.postNumber} ${authorLabel}${replySuffix}${post.createdAt ? ` · ${post.createdAt}` : ""}`;
    sections.push(`${metaLine}\n\n${content || "_（该楼层无正文内容）_"}`);
  }

  const body =
    sections.length > 0
      ? sections.join("\n\n---\n\n")
      : "_（暂无已加载的楼层内容）_";

  return {
    fileName: buildMarkdownExportFileName(summary.id, title),
    markdown: `${headerLines.join("\n")}${body}\n`,
    postCountExported: selectedPosts.length,
  };
}
