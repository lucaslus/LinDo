import React, { useMemo, useState } from "react";
import { unicodeForShortcode } from "../lib/emojiShortcodes";
import { TRANSPARENT_1PX_GIF, useForumImageSrc } from "../lib/forumMedia";
import { getCustomSiteEmojiUrl, getCustomSiteEmojiVersion } from "../lib/markdownPreview";

export interface TopicTitleSegment {
  text: string;
  emojiUrl?: string;
  emojiAlt?: string;
}

const RE_TITLE_SHORTCODE = /(?<![a-zA-Z0-9:]):([a-zA-Z0-9_+-]{2,36}(?::t[2-6])?):(?![a-zA-Z0-9:])/g;
const RE_FANCY_IMG = /<img\b[^>]*>/gi;
const RE_HTML_TAGS = /<[^>]+>/g;
const RE_ATTR_SRC = /\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_ALT = /\balt\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_TITLE = /\btitle\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;
const RE_ATTR_CLASS = /\bclass\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i;

function extractAttr(tag: string, re: RegExp): string {
  const m = re.exec(tag);
  if (!m) return "";
  return (m[1] || m[2] || m[3] || "").trim();
}

function decodeTitleEntities(raw: string): string {
  if (!raw.includes("&")) return raw;
  return raw
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/&hellip;/g, "…")
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => {
      const cp = parseInt(hex, 16);
      return Number.isFinite(cp) ? String.fromCodePoint(cp) : _;
    })
    .replace(/&#(\d+);/g, (_, dec) => {
      const cp = parseInt(dec, 10);
      return Number.isFinite(cp) ? String.fromCodePoint(cp) : _;
    });
}

function normalizeTrustedEmojiUrl(rawUrl: string): string | null {
  const trimmed = rawUrl.trim();
  if (!trimmed) return null;
  if (/^https:\/\//i.test(trimmed)) return trimmed;
  if (trimmed.startsWith("//")) return `https:${trimmed}`;
  if (trimmed.startsWith("/")) return `https://linux.do${trimmed}`;
  return null;
}

function appendShortcodeSegments(rawText: string, out: TopicTitleSegment[]): void {
  if (!rawText) return;
  if (!rawText.includes(":")) {
    out.push({ text: rawText });
    return;
  }
  RE_TITLE_SHORTCODE.lastIndex = 0;
  let cursor = 0;
  let m: RegExpExecArray | null;
  while ((m = RE_TITLE_SHORTCODE.exec(rawText)) !== null) {
    if (m.index > cursor) {
      out.push({ text: rawText.slice(cursor, m.index) });
    }
    const full = m[0];
    const code = m[1];
    const customUrl = getCustomSiteEmojiUrl(code);
    if (customUrl) {
      out.push({ text: full, emojiUrl: customUrl, emojiAlt: full });
    } else {
      const uni = unicodeForShortcode(code);
      if (uni) {
        out.push({ text: uni });
      } else {
        out.push({ text: full });
      }
    }
    cursor = m.index + full.length;
  }
  if (cursor < rawText.length) {
    out.push({ text: rawText.slice(cursor) });
  }
}

export function parseTopicTitleSegments(
  title: string,
  fancyTitle?: string | null
): TopicTitleSegment[] {
  const safeTitle = title || "";
  const safeFancy = (fancyTitle || "").trim();
  const hasFancyImg = safeFancy.length > 0 && /<img\b/i.test(safeFancy);
  if (!hasFancyImg) {
    if (!safeTitle.includes(":")) {
      return [{ text: safeTitle }];
    }
    const out: TopicTitleSegment[] = [];
    appendShortcodeSegments(safeTitle, out);
    return out.length > 0 ? out : [{ text: safeTitle }];
  }

  const out: TopicTitleSegment[] = [];
  RE_FANCY_IMG.lastIndex = 0;
  let cursor = 0;
  let matchedEmoji = false;
  let m: RegExpExecArray | null;
  while ((m = RE_FANCY_IMG.exec(safeFancy)) !== null) {
    if (m.index > cursor) {
      const chunk = decodeTitleEntities(safeFancy.slice(cursor, m.index).replace(RE_HTML_TAGS, ""));
      appendShortcodeSegments(chunk, out);
    }
    const tag = m[0];
    const cls = extractAttr(tag, RE_ATTR_CLASS).toLowerCase();
    const alt = decodeTitleEntities(extractAttr(tag, RE_ATTR_ALT) || extractAttr(tag, RE_ATTR_TITLE));
    const isEmoji = cls.includes("emoji") || (alt.startsWith(":") && alt.endsWith(":") && alt.length >= 3);
    if (isEmoji) {
      matchedEmoji = true;
      const code = alt.replace(/^:|:$/g, "");
      const isCustom = cls.includes("emoji-custom") || Boolean(getCustomSiteEmojiUrl(code));
      const uni = !isCustom && code ? unicodeForShortcode(code) : undefined;
      if (uni) {
        out.push({ text: uni });
      } else {
        const src = normalizeTrustedEmojiUrl(decodeTitleEntities(extractAttr(tag, RE_ATTR_SRC)))
          ?? (code ? getCustomSiteEmojiUrl(code) : null);
        if (src) {
          out.push({ text: alt || " ", emojiUrl: src, emojiAlt: alt || "表情" });
        } else if (alt) {
          out.push({ text: alt });
        }
      }
    }
    cursor = m.index + tag.length;
  }
  if (cursor < safeFancy.length) {
    const tail = decodeTitleEntities(safeFancy.slice(cursor).replace(RE_HTML_TAGS, ""));
    appendShortcodeSegments(tail, out);
  }
  if (!matchedEmoji || out.length === 0) {
    const fallback: TopicTitleSegment[] = [];
    appendShortcodeSegments(safeTitle, fallback);
    return fallback.length > 0 ? fallback : [{ text: safeTitle }];
  }
  return out;
}

export function resolvePlainTopicTitle(title: string, fancyTitle?: string | null): string {
  const safeTitle = title || "";
  if (!safeTitle.includes(":") && !(fancyTitle && /<img\b/i.test(fancyTitle))) {
    return safeTitle;
  }
  const segs = parseTopicTitleSegments(safeTitle, fancyTitle);
  return segs.map((s) => s.text).join("").trim() || safeTitle;
}

function InlineTitleEmojiImg({ src, alt }: { src: string; alt: string }) {
  const [failed, setFailed] = useState(false);
  const resolvedSrc = useForumImageSrc(src, TRANSPARENT_1PX_GIF, 0, () => setFailed(true));
  if (failed) {
    return <>{alt}</>;
  }
  return (
    <img
      src={resolvedSrc || src}
      alt={alt}
      title={alt}
      loading="lazy"
      decoding="async"
      onError={() => setFailed(true)}
      className="mx-[1px] inline-block h-[1.15em] w-[1.15em] align-[-0.2em] object-contain"
    />
  );
}

export const TopicTitleText = React.memo(function TopicTitleText({
  title,
  fancyTitle,
}: {
  title: string;
  fancyTitle?: string | null;
}) {
  const emojiVer = getCustomSiteEmojiVersion();
  const segments = useMemo(
    () => parseTopicTitleSegments(title, fancyTitle),
    [title, fancyTitle, emojiVer]
  );
  if (segments.length === 1 && !segments[0].emojiUrl) {
    return <>{segments[0].text}</>;
  }
  return (
    <>
      {segments.map((seg, idx) =>
        seg.emojiUrl ? (
          <InlineTitleEmojiImg key={idx} src={seg.emojiUrl} alt={seg.emojiAlt || seg.text} />
        ) : (
          <React.Fragment key={idx}>{seg.text}</React.Fragment>
        )
      )}
    </>
  );
});
