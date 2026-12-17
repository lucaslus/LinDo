/**
 * 帖子楼层个人签名（`user_signature`）安全消毒、动静态分类与视口动态 SVG 并发槽位池。
 * 对齐 Android `PostSignatureView.kt` & `PostSignaturePlatform.android.kt`（v1.1.64-beta.2）。
 */

export type SignatureRenderKind = 'empty' | 'static_or_raster' | 'animated_svg';
export const SIGNATURE_SAFE_HTTPS_BASE_URL: string = 'https://appassets.androidplatform.net/';

export const SIGNATURE_DOCUMENT_URL: string = SIGNATURE_SAFE_HTTPS_BASE_URL + 'lindo/signature.html';

export class NormalizedPostSignature {
  darkImageUrl: string;
  lightImageUrl: string;
  sanitizedHtml: string;
  plainTextFallback: string;
  singleImageUrl: string;
  primaryLinkUrl: string;
  kind: SignatureRenderKind;

  constructor(
    sanitizedHtml: string = '',
    plainTextFallback: string = '',
    singleImageUrl: string = '',
    primaryLinkUrl: string = '',
    kind: SignatureRenderKind = 'empty',
    darkImageUrl: string = '',
    lightImageUrl: string = ''
  ) {
    this.sanitizedHtml = sanitizedHtml;
    this.plainTextFallback = plainTextFallback;
    this.singleImageUrl = singleImageUrl;
    this.primaryLinkUrl = primaryLinkUrl;
    this.kind = kind;
    this.darkImageUrl = darkImageUrl;
    this.lightImageUrl = lightImageUrl;
  }

  resolveStaticImageUrl(isDark: boolean): string {
    const preferred: string = isDark ? this.darkImageUrl : this.lightImageUrl;
    return preferred.length > 0 ? preferred : this.singleImageUrl;
  }
}

const BARE_URL_SIGNATURE_RE: RegExp = /^(https?:\/\/\S+|\/\/\S+|\/uploads\/\S+)$/i;
const MD_IMAGE_SIGNATURE_RE: RegExp = /^!\[[^\]]*\]\((https?:\/\/[^\s)]+|\/\/[^\s)]+|\/uploads\/[^\s)]+)\)$/i;
const INLINE_SVG_ANIM_RE: RegExp = /<animate\b|<animateTransform\b|<animateMotion\b|<set\b|@keyframes\b|animation\s*:/i;

const KNOWN_DYNAMIC_SVG_HOST_HINTS: string[] = [
  'readme-typing-svg',
  'github-readme-stats',
  'shields.io',
  'komarev.com',
  'wakatime.com/badge',
  'capsule-render',
  'skillicons.dev',
  'streak-stats',
  'activity-graph'
];

export function resolveSignatureAssetUrl(rawUrl: string): string {
  const trimmed: string = rawUrl.trim().replace(/&amp;/gi, '&');
  const lower: string = trimmed.toLowerCase();
  if (lower.startsWith('https://') || lower.startsWith('http://')) {
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return 'https:' + trimmed;
  }
  if (trimmed.startsWith('/')) {
    return 'https://linux.do' + trimmed;
  }
  return trimmed;
}

function escapeHtmlAttr(value: string): string {
  return value
    .split('&').join('&amp;')
    .split('"').join('&quot;')
    .split('\'').join('&#39;')
    .split('<').join('&lt;')
    .split('>').join('&gt;');
}

export function isFirstPartyProtectedSignatureHost(rawUrl: string): boolean {
  const clean: string = rawUrl.trim().toLowerCase();
  if (!clean.startsWith('https://') && !clean.startsWith('http://')) {
    return false;
  }
  const rest: string = clean.slice(clean.indexOf('://') + 3);
  const slashIdx: number = rest.search(/[/?#]/);
  const authority: string = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
  const atIdx: number = authority.lastIndexOf('@');
  const hostPort: string = atIdx >= 0 ? authority.slice(atIdx + 1) : authority;
  const colonIdx: number = hostPort.indexOf(':');
  const host: string = (colonIdx >= 0 ? hostPort.slice(0, colonIdx) : hostPort).trim();
  return host === 'linux.do' || host.endsWith('.linux.do');
}

export function isLikelySvgSignatureUrl(url: string): boolean {
  const clean: string = url.trim().toLowerCase();
  if (clean.length === 0) {
    return false;
  }
  const hashIdx: number = clean.indexOf('#');
  const noHash: string = hashIdx >= 0 ? clean.slice(0, hashIdx) : clean;
  const qIdx: number = noHash.indexOf('?');
  const pathPart: string = qIdx >= 0 ? noHash.slice(0, qIdx) : noHash;
  if (pathPart.endsWith('.svg')) {
    return true;
  }
  if (clean.includes('format=svg') || clean.includes('.svg?') || pathPart.includes('/svg')) {
    return true;
  }
  for (let i = 0; i < KNOWN_DYNAMIC_SVG_HOST_HINTS.length; i++) {
    if (clean.includes(KNOWN_DYNAMIC_SVG_HOST_HINTS[i])) {
      return true;
    }
  }
  return false;
}

const MEDIA_ATTRIBUTE: RegExp = /\smedia\s*=\s*(?:"([^"]*)"|'([^']*)')/i;
const SRCSET_ATTRIBUTE: RegExp = /\ssrcset\s*=\s*(?:"([^"]*)"|'([^']*)')/i;

function sourceTheme(tag: string): string {
  const m: RegExpExecArray | null = MEDIA_ATTRIBUTE.exec(tag);
  if (m === null) {
    return '';
  }
  const theme: RegExpExecArray | null = /prefers-color-scheme\s*:\s*(dark|light)\b/i.exec(m[1] || m[2] || '');
  return theme === null ? '' : theme[1].toLowerCase();
}

export function isDirectSignatureImageAssetHref(url: string): boolean {
  return /\.(?:png|jpe?g|webp|gif|avif|bmp|svg)(?:[?#]|$)|\/uploads\/(?:default|short-url)\/|(?:^|\/\/)(?:[^/]+\.)?ldstatic\.com\/(?:original|optimized)\//i.test(url);
}

export function isSignatureSvgResource(url: string): boolean {
  return isLikelySvgSignatureUrl(url) && isAllowedSignatureWebViewRequestUrl(url, false);
}

export function signatureLoadFailed(url: string, mainFrame: boolean): boolean {
  return mainFrame || isSignatureSvgResource(url);
}

export function isSignatureSvgDocument(text: string): boolean {
  return /^\s*(?:<\?xml[^>]*>\s*)?(?:<!--[\s\S]*?-->\s*)*<svg(?:\s|>)/i.test(text.slice(0, 2048));
}

export function normalizeAndClassifySignature(rawSignature: string): NormalizedPostSignature {
  const trimmed: string = rawSignature.trim();
  if (trimmed.length === 0) {
    return new NormalizedPostSignature('', '', '', '', 'empty');
  }

  let expandedHtml: string = trimmed;
  if (!trimmed.includes('<') && BARE_URL_SIGNATURE_RE.test(trimmed)) {
    const resolved: string = resolveSignatureAssetUrl(trimmed);
    expandedHtml = '<img class="signature-img" src="' + escapeHtmlAttr(resolved) + '" alt="signature" />';
  } else {
    const mdMatch: RegExpExecArray | null = MD_IMAGE_SIGNATURE_RE.exec(trimmed);
    if (mdMatch !== null && (mdMatch[1] ?? '').length > 0) {
      const resolved: string = resolveSignatureAssetUrl(mdMatch[1] ?? '');
      expandedHtml = '<img class="signature-img" src="' + escapeHtmlAttr(resolved) + '" alt="signature" />';
    }
  }

  let sanitized: string = expandedHtml;
  for (let pass = 0; pass < 4; pass++) {
    const prev: string = sanitized;
    sanitized = sanitized.replace(
      /<(script|iframe|object|embed|foreignObject|audio|video|form|meta|base|applet)\b[^>]*>[\s\S]*?<\/\1\s*>/gi,
      ''
    );
    sanitized = sanitized.replace(
      /<(script|iframe|object|embed|foreignObject|audio|video|form|meta|base|applet|input|button|textarea)\b[^>]*\/?>/gi,
      ''
    );
    if (sanitized === prev) {
      break;
    }
  }
  sanitized = sanitized.replace(/\s+on[a-z0-9_-]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '');
  sanitized = sanitized.replace(
    /\b(href|src|xlink:href)\s*=\s*(?:"\s*(?:javascript:|vbscript:|data:text\/html)[^"]*"|'\s*(?:javascript:|vbscript:|data:text\/html)[^']*'|(?:\s*(?:javascript:|vbscript:|data:text\/html)[^\s>]*))/gi,
    ''
  );
  sanitized = sanitized
    .replace(/\bsrc\s*=\s*"\/uploads\//gi, 'src="https://linux.do/uploads/')
    .replace(/\bsrc\s*=\s*'\/uploads\//gi, 'src=\'https://linux.do/uploads/')
    .trim();

  if (sanitized.length === 0) {
    return new NormalizedPostSignature('', '', '', '', 'empty');
  }

  const imgUrls: string[] = [];
  const imgRe: RegExp = /<img\b[^>]*?\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)')[^>]*>/gi;
  let imgMatch: RegExpExecArray | null = imgRe.exec(sanitized);
  while (imgMatch !== null) {
    const rawImg: string = ((imgMatch[1] ?? '').length > 0 ? (imgMatch[1] ?? '') : (imgMatch[2] ?? '')).trim();
    if (rawImg.length > 0) {
      imgUrls.push(resolveSignatureAssetUrl(rawImg));
    }
    imgMatch = imgRe.exec(sanitized);
  }

  const sources: string[] = sanitized.match(/<source\b[^>]*>/gi) ?? [];
  const assets: string[] = imgUrls.slice();
  let darkUrl: string = '';
  let lightUrl: string = '';
  for (let i = 0; i < sources.length; i++) {
    const m: RegExpExecArray | null = SRCSET_ATTRIBUTE.exec(sources[i]);
    if (m === null) {
      continue;
    }
    const src: string = resolveSignatureAssetUrl((m[1] || m[2] || '').split(',')[0].trim().split(/\s+/)[0]);
    if (!/^https?:\/\//i.test(src)) {
      continue;
    }
    assets.push(src);
    const theme: string = sourceTheme(sources[i]);
    if (theme === 'dark' && darkUrl.length === 0) {
      darkUrl = src;
    } else if (theme === 'light' && lightUrl.length === 0) {
      lightUrl = src;
    }
  }

  let firstLink: string = '';
  const anchorRe: RegExp = /<a\b[^>]*?\bhref\s*=\s*(?:"([^"]+)"|'([^']+)')[^>]*>/i;
  const anchorMatch: RegExpExecArray | null = anchorRe.exec(sanitized);
  if (anchorMatch !== null) {
    const rawHref: string = ((anchorMatch[1] ?? '').length > 0 ? (anchorMatch[1] ?? '') : (anchorMatch[2] ?? '')).trim();
    if (rawHref.length > 0) {
      firstLink = resolveSignatureAssetUrl(rawHref);
    }
  }

  const plainText: string = sanitized
    .replace(/<[^>]+>/g, ' ')
    .split('&nbsp;').join(' ')
    .split('&amp;').join('&')
    .split('&lt;').join('<')
    .split('&gt;').join('>')
    .split('&quot;').join('"')
    .split('&#39;').join('\'')
    .replace(/\s+/g, ' ')
    .trim();

  const hasInlineSvg: boolean = sanitized.toLowerCase().includes('<svg');
  const hasAnimatedInlineSvg: boolean = hasInlineSvg && INLINE_SVG_ANIM_RE.test(sanitized);
  if (!/^https?:\/\//i.test(firstLink) ||
    (plainText.length === 0 && (assets.includes(firstLink) || isDirectSignatureImageAssetHref(firstLink)))) {
    firstLink = '';
  }
  const protectedAsset: boolean = assets.some((url: string) => isFirstPartyProtectedSignatureHost(url));
  const hasSvgImageUrl: boolean = !protectedAsset && assets.some((url: string) => isLikelySvgSignatureUrl(url));

  if (!hasInlineSvg && assets.length === 0 && plainText.length === 0) {
    return new NormalizedPostSignature();
  }

  const singleImage: string = imgUrls.length > 0 ? imgUrls[0] : (darkUrl || lightUrl);
  const kind: SignatureRenderKind = (hasAnimatedInlineSvg || hasSvgImageUrl)
    ? 'animated_svg'
    : 'static_or_raster';

  return new NormalizedPostSignature(
    sanitized,
    plainText,
    singleImage,
    firstLink,
    kind,
    darkUrl,
    lightUrl
  );
}

export function buildSignatureWebViewDocument(sanitizedFragment: string, isDark: boolean): string {
  const scheme: string = isDark ? 'dark' : 'light';
  const fragment: string = sanitizedFragment.replace(/<source\b[^>]*>/gi, (tag: string): string => {
    const theme: string = sourceTheme(tag);
    return theme.length === 0 ? tag : tag.replace(MEDIA_ATTRIBUTE, theme === scheme ? ' media="all"' : ' media="not all"');
  });
  const fg: string = isDark ? '#9CA3AF' : '#6B7280';
  const linkFg: string = isDark ? '#E5B84B' : '#B45309';
  return '<!DOCTYPE html>' +
    '<html><head><meta charset="utf-8" />' +
    '<meta name="color-scheme" content="' + scheme + '" />' +
    '<meta name="referrer" content="no-referrer" />' +
    '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no" />' +
    '<style>' +
    'html,body{color-scheme:' + scheme + ';margin:0;padding:0;background:transparent;color:' + fg + ';' +
    'font-family:-apple-system,BlinkMacSystemFont,sans-serif;font-size:12px;line-height:1.4;' +
    'max-height:60px;overflow:hidden;user-select:none;-webkit-user-select:none;}' +
    '.sig-wrap{display:flex;align-items:center;max-height:60px;overflow:hidden;contain:layout paint style;transform:translateZ(0);backface-visibility:hidden;}' +
    'p{margin:0;}' +
    'a{color:' + linkFg + ';text-decoration:none;}' +
    '*{filter:none !important;backdrop-filter:none !important;box-shadow:none !important;}' +
    'img,svg{max-height:58px !important;max-width:100% !important;width:auto;height:auto;object-fit:contain;display:block;transform:translateZ(0);backface-visibility:hidden;}' +
    '</style></head>' +
    '<body><div class="sig-wrap">' + fragment + '</div></body></html>';
}

export function isAllowedSignatureWebViewRequestUrl(rawUrl: string, isForMainFrame: boolean): boolean {
  const url: string = rawUrl.trim();
  if (url.length === 0) {
    return false;
  }
  const lower: string = url.toLowerCase();
  if (isForMainFrame) {
    return lower.startsWith('about:blank') ||
      lower.startsWith('about:srcdoc') ||
      lower.startsWith('data:text/html') ||
      lower === SIGNATURE_DOCUMENT_URL ||
      lower === SIGNATURE_SAFE_HTTPS_BASE_URL ||
      lower === 'https://appassets.androidplatform.net';
  }
  if (lower.startsWith('about:blank') || lower.startsWith('data:image/')) {
    return true;
  }
  if (!lower.startsWith('https://')) {
    return false;
  }
  const rest: string = lower.slice('https://'.length);
  const slashIdx: number = rest.search(/[/?#]/);
  const authority: string = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
  const atIdx: number = authority.lastIndexOf('@');
  const hostPort: string = atIdx >= 0 ? authority.slice(atIdx + 1) : authority;
  let host: string = hostPort;
  if (hostPort.startsWith('[')) {
    const closeBracket: number = hostPort.indexOf(']');
    host = closeBracket >= 0 ? hostPort.slice(1, closeBracket) : hostPort;
  } else {
    const colonIdx: number = hostPort.indexOf(':');
    host = colonIdx >= 0 ? hostPort.slice(0, colonIdx) : hostPort;
  }
  host = host.trim();
  if (
    host.length === 0 ||
    host === 'localhost' ||
    host === '127.0.0.1' ||
    host === '::1' ||
    host === '[::1]' ||
    host === '0.0.0.0' ||
    host === 'appassets.androidplatform.net'
  ) {
    return false;
  }
  // 辅助签名 WebView 严禁绕过单飞桥接直连 linux.do 源站
  if (host === 'linux.do' || host.endsWith('.linux.do')) {
    return false;
  }
  return true;
}

export function isAllowedSignatureSubresourceUrl(rawUrl: string): boolean {
  return isAllowedSignatureWebViewRequestUrl(rawUrl, false);
}

/**
 * 视口内动态 SVG 签名沙箱 WebView 全局并发槽位池（最多同时存活 3 个，超出自动平滑降级为静态渲染）。
 */
export class AnimatedSignatureSlotPool {
  static readonly MAX_ACTIVE_SLOTS: number = 3;
  private static nextToken: number = 1;
  private static activeTokens: Set<number> = new Set<number>();

  static tryAcquire(): number {
    if (AnimatedSignatureSlotPool.activeTokens.size >= AnimatedSignatureSlotPool.MAX_ACTIVE_SLOTS) {
      return 0;
    }
    const token: number = AnimatedSignatureSlotPool.nextToken;
    AnimatedSignatureSlotPool.nextToken += 1;
    AnimatedSignatureSlotPool.activeTokens.add(token);
    return token;
  }

  static release(token: number): void {
    if (token <= 0) {
      return;
    }
    AnimatedSignatureSlotPool.activeTokens.delete(token);
  }

  static activeCountForTest(): number {
    return AnimatedSignatureSlotPool.activeTokens.size;
  }

  static resetForTest(): void {
    AnimatedSignatureSlotPool.activeTokens.clear();
  }
}
